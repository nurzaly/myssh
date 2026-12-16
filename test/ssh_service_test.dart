import 'dart:async';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssh_butang/models.dart';
import 'package:ssh_butang/ssh_service.dart';

/// Socket palsu: hanya merekod sama ada ia ditutup.
class FakeSocket implements SSHSocket {
  bool destroyed = false;
  final _in = StreamController<Uint8List>();
  final _out = StreamController<List<int>>();

  @override
  Stream<Uint8List> get stream => _in.stream;
  @override
  StreamSink<List<int>> get sink => _out.sink;
  @override
  Future<void> get done => _in.done;
  @override
  Future<void> close() async => destroy();
  @override
  void destroy() => destroyed = true;
  @override
  Future<void> flush() async {}
}

final server = Server(
    id: '1', name: 't', host: 'tiada.example', username: 'u', password: 'p');

void main() {
  test('Henti semasa menyambung: berhenti serta-merta, socket lewat ditutup',
      () async {
    final pending = Completer<SSHSocket>();
    final run = SshRun();
    final sw = Stopwatch()..start();
    Timer(const Duration(milliseconds: 50), run.cancel);

    await expectLater(
      SshService.run(
        server: server,
        command: 'true',
        onOutput: (_) {},
        onTrustHost: (_) async => true,
        handle: run,
        connect: (_, __) => pending.future, // server tidak menjawab
      ),
      throwsA(isA<SshCancelled>()),
    );
    expect(sw.elapsedMilliseconds, lessThan(1000));

    // Sambungan siap selepas dihentikan → mesti terus ditutup.
    final lateSocket = FakeSocket();
    pending.complete(lateSocket);
    await Future<void>.delayed(Duration.zero);
    expect(lateSocket.destroyed, isTrue);
  });

  test('Henti semasa menyambung: ralat sambungan lewat diabaikan', () async {
    final pending = Completer<SSHSocket>();
    final run = SshRun()..cancel();
    await expectLater(
      SshService.run(
        server: server,
        command: 'true',
        onOutput: (_) {},
        onTrustHost: (_) async => true,
        handle: run,
        connect: (_, __) => pending.future,
      ),
      throwsA(isA<SshCancelled>()),
    );
    pending.completeError(Exception('Connection timed out'));
    await Future<void>.delayed(Duration.zero);
  });
}
