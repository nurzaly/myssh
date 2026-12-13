import 'dart:convert';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';

import 'models.dart';

class SshService {
  static String _hex(Uint8List b) =>
      b.map((x) => x.toRadixString(16).padLeft(2, '0')).join(':');

  /// Sambung ke server, jalankan [command], hantar output secara langsung
  /// ke [onOutput]. Pulangkan exit code.
  ///
  /// Host key: kali pertama, cap jari disimpan melalui [onTrustHost].
  /// Selepas itu, jika cap jari berubah, sambungan ditolak (elak MITM).
  static Future<int?> run({
    required Server server,
    required String command,
    required void Function(String text) onOutput,
    required Future<void> Function(String fingerprint) onTrustHost,
  }) async {
    final socket = await SSHSocket.connect(
      server.host,
      server.port,
      timeout: const Duration(seconds: 10),
    );

    String? mismatch;
    final hasPassword = (server.password ?? '').isNotEmpty;
    final hasKey = (server.privateKey ?? '').isNotEmpty;

    final client = SSHClient(
      socket,
      username: server.username,
      onPasswordRequest: hasPassword ? () => server.password! : null,
      identities: hasKey
          ? SSHKeyPair.fromPem(
              server.privateKey!,
              (server.passphrase ?? '').isEmpty ? null : server.passphrase,
            )
          : null,
      onVerifyHostKey: (type, fingerprint) async {
        final fp = _hex(fingerprint);
        if (server.hostFingerprint == null) {
          await onTrustHost(fp);
          return true;
        }
        if (server.hostFingerprint == fp) return true;
        mismatch = fp;
        return false;
      },
    );

    try {
      await client.authenticated;
      final session = await client.execute(command);
      const decoder = Utf8Decoder(allowMalformed: true);
      await Future.wait([
        decoder.bind(session.stdout).forEach(onOutput),
        decoder.bind(session.stderr).forEach(onOutput),
      ]);
      await session.done;
      return session.exitCode;
    } catch (e) {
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
      client.close();
    }
  }
}
