import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ssh_butang/main.dart';
import 'package:ssh_butang/models.dart';
import 'package:ssh_butang/repo.dart';
import 'package:ssh_butang/screens.dart';

/// Tetapkan keadaan repo terus (tanpa baca storage sebenar).
void setRepo({List<Server> servers = const [], String? loadError}) {
  final repo = ServerRepo.instance;
  repo.servers = List.of(servers);
  repo.loadError = loadError;
  repo.loaded = true;
}

void main() {
  testWidgets('senarai server, butang arahan dan borang arahan dipaparkan',
      (t) async {
    setRepo(servers: [
      Server(
        id: 's1',
        name: 'VPS Ujian',
        host: '10.0.0.1',
        username: 'deploy',
        password: 'x',
        commands: presetCommands(),
      ),
    ]);
    await t.pumpWidget(const App());
    expect(find.text('SSH Butang'), findsOneWidget);
    expect(find.text('VPS Ujian'), findsOneWidget);

    await t.tap(find.text('VPS Ujian'));
    await t.pumpAndSettle();
    expect(find.text('Restart Nginx'), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber), findsOneWidget);

    await t.tap(find.byIcon(Icons.add));
    await t.pumpAndSettle();
    expect(find.text('Arahan Baru'), findsOneWidget);
  });

  testWidgets('ralat storage: paparan ralat tanpa butang tambah', (t) async {
    setRepo(loadError: 'ujian');
    await t.pumpWidget(const App());
    expect(find.text('Data tersimpan tidak dapat dibaca.'), findsOneWidget);
    expect(find.text('Cuba lagi'), findsOneWidget);
    expect(find.byType(FloatingActionButton), findsNothing);
  });

  test('simpanan disekat bila storage gagal dibaca', () async {
    setRepo(loadError: 'ujian');
    expect(
      () => ServerRepo.instance.upsert(
          Server(id: 'x', name: 'x', host: 'h', username: 'u')),
      throwsStateError,
    );
    expect(ServerRepo.instance.servers, isEmpty);
  });

  test('Server toJson/fromJson kekal sama', () {
    final s = Server(
      id: 'a',
      name: 'n',
      host: 'h',
      port: 2222,
      username: 'u',
      privateKey: 'k',
      hostFingerprint: 'SHA256:abc',
      commands: [SshCommand(id: 'c', label: 'L', command: 'ls', confirm: true)],
    );
    final r = Server.fromJson(s.toJson());
    expect(r.toJson(), s.toJson());
  });
}
