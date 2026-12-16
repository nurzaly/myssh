import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';

import 'models.dart';

/// Pemegang untuk satu larian arahan — panggil [cancel] untuk hentikan
/// arahan dan tutup sambungan SSH.
class SshRun {
  final _cancelled = Completer<void>();
  SSHSocket? _socket;
  SSHClient? _client;
  SSHSession? _session;
  bool _finished = false;

  bool get isCancelled => _cancelled.isCompleted;

  /// Hentikan arahan. Tiada kesan jika larian sudah tamat.
  void cancel() {
    if (_finished || isCancelled) return;
    _cancelled.complete();
    final session = _session;
    if (session == null) {
      _closeConnection();
      return;
    }
    // Minta server hentikan proses dahulu (tanpa isyarat, proses yang
    // tidak menulis output boleh terus berjalan selepas sambungan ditutup),
    // kemudian tutup sambungan.
    try {
      session.kill(SSHSignal.TERM);
    } catch (_) {}
    Timer(const Duration(milliseconds: 500), _closeConnection);
  }

  void _closeConnection() {
    _client?.close();
    _socket?.destroy();
  }
}

/// Keputusan larian: exit code, atau nama isyarat jika proses dibunuh
/// oleh isyarat (contohnya `TERM`, `KILL`).
class SshExit {
  final int? code;
  final String? signal;
  const SshExit({this.code, this.signal});
}

/// Buka sambungan TCP ke server (boleh diganti dalam ujian).
typedef SshConnect = Future<SSHSocket> Function(String host, int port);

Future<SSHSocket> _defaultConnect(String host, int port) =>
    SSHSocket.connect(host, port, timeout: const Duration(seconds: 10));

class SshCancelled implements Exception {
  @override
  String toString() => 'Dihentikan oleh pengguna.';
}

class SshService {
  /// Format lama (versi 1.0.0): hex bagi bait cap jari.
  static String _legacyHex(Uint8List b) =>
      b.map((x) => x.toRadixString(16).padLeft(2, '0')).join(':');

  /// dartssh2 memberi cap jari sebagai teks `SHA256:<base64>`, sama seperti
  /// output `ssh-keygen -lf`. Jika bukan teks, guna hex.
  static String _fingerprint(Uint8List b) {
    try {
      final s = utf8.decode(b);
      if (s.startsWith('SHA256:') || s.startsWith('MD5:')) return s;
    } catch (_) {}
    return _legacyHex(b);
  }

  /// Sambung ke server, jalankan [command], hantar output secara langsung
  /// ke [onOutput]. Pulangkan exit code / isyarat.
  ///
  /// Host key: kali pertama, [onTrustHost] dipanggil dengan cap jari;
  /// sambungan diteruskan hanya jika ia pulangkan `true`. Selepas itu,
  /// jika cap jari berubah, sambungan ditolak (elak MITM).
  static Future<SshExit> run({
    required Server server,
    required String command,
    required void Function(String text) onOutput,
    required Future<bool> Function(String fingerprint) onTrustHost,
    SshRun? handle,
    SshConnect connect = _defaultConnect,
  }) async {
    final run = handle ?? SshRun();

    final hasPassword = (server.password ?? '').isNotEmpty;
    final hasKey = (server.privateKey ?? '').isNotEmpty;

    // Baca private key dahulu supaya ralat key/passphrase jelas dan tiada
    // socket dibuka sia-sia.
    List<SSHKeyPair>? identities;
    if (hasKey) {
      try {
        identities = SSHKeyPair.fromPem(
          server.privateKey!,
          (server.passphrase ?? '').isEmpty ? null : server.passphrase,
        );
      } catch (e) {
        throw Exception(
          'Private key tidak dapat dibaca. Semak format PEM dan passphrase.\n'
          '($e)',
        );
      }
    }

    // Tunggu sambungan ATAU permintaan henti, mana yang dahulu — supaya
    // Henti berkesan serta-merta walaupun server tidak menjawab.
    final connecting = connect(server.host, server.port);
    final SSHSocket socket;
    try {
      socket = await Future.any<SSHSocket>([
        connecting,
        run._cancelled.future.then<SSHSocket>((_) => throw SshCancelled()),
      ]);
    } on SshCancelled {
      // Jika sambungan siap kemudian, tutup terus.
      connecting.then((s) => s.destroy(), onError: (_) {});
      rethrow;
    }
    run._socket = socket;
    if (run.isCancelled) {
      socket.destroy();
      throw SshCancelled();
    }

    String? mismatch;
    bool rejectedByUser = false;

    final client = SSHClient(
      socket,
      username: server.username,
      identities: identities,
      onPasswordRequest: hasPassword ? () => server.password! : null,
      // Sesetengah server hanya benarkan "keyboard-interactive" untuk
      // login password — jawab setiap soalan dengan password.
      onUserInfoRequest: hasPassword
          ? (req) => req.prompts.map((_) => server.password!).toList()
          : null,
      onVerifyHostKey: (type, fingerprint) async {
        final fp = _fingerprint(fingerprint);
        final stored = server.hostFingerprint;
        if (stored == null) {
          final ok = await onTrustHost(fp);
          if (!ok) rejectedByUser = true;
          return ok;
        }
        if (stored == fp || stored == _legacyHex(fingerprint)) return true;
        mismatch = fp;
        return false;
      },
    );
    run._client = client;

    Future<SshExit> work() async {
      await client.authenticated;
      final session = await client.execute(command);
      run._session = session;
      if (run.isCancelled) session.kill(SSHSignal.TERM);
      const decoder = Utf8Decoder(allowMalformed: true);
      await Future.wait([
        decoder.bind(session.stdout).forEach(onOutput),
        decoder.bind(session.stderr).forEach(onOutput),
      ]);
      await session.done;
      return SshExit(
        code: session.exitCode,
        signal: session.exitSignal?.signalName,
      );
    }

    try {
      return await Future.any<SshExit>([
        work(),
        run._cancelled.future.then<SshExit>((_) => throw SshCancelled()),
      ]);
    } catch (e) {
      if (run.isCancelled) throw SshCancelled();
      if (rejectedByUser) {
        throw Exception('Host key tidak dipercayai — sambungan dibatalkan.');
      }
      if (mismatch != null) {
        throw Exception(
          'Host key server telah BERUBAH!\n'
          'Disimpan: ${server.hostFingerprint}\n'
          'Sekarang: $mismatch\n'
          'Jika anda pasti server ini sah (contoh: baru reinstall), '
          'edit server dan tekan "Reset host key".',
        );
      }
      rethrow;
    } finally {
      // Jika dihentikan, SshRun.cancel() tutup sambungan selepas isyarat
      // TERM sempat dihantar.
      if (!run.isCancelled) {
        run._finished = true;
        client.close();
      }
    }
  }
}
