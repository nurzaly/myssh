import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ssh_butang/main.dart';
import 'package:ssh_butang/models.dart';
import 'package:ssh_butang/repo.dart';
import 'package:ssh_butang/screens.dart';

const _storageChannel =
    MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

/// Pasang storage palsu; dibuang semula selepas ujian.
void mockStorage(WidgetTester t, Future<Object?> Function(MethodCall) handler) {
  final messenger = t.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(_storageChannel, handler);
  addTearDown(() => messenger.setMockMethodCallHandler(_storageChannel, null));
}

/// Storage palsu yang lambat (seperti Keystore pada telefon sebenar).
void slowStorage(WidgetTester t, {int ms = 100}) => mockStorage(
    t, (call) => Future.delayed(Duration(milliseconds: ms), () => null));

/// Storage palsu yang sentiasa gagal menulis.
void failingStorage(WidgetTester t) => mockStorage(
    t,
    (call) async =>
        throw PlatformException(code: 'Keystore', message: 'gagal tulis'));

Server sampleServer() => Server(
      id: 's1',
      name: 'VPS Ujian',
      host: '10.0.0.1',
      username: 'deploy',
      password: 'x',
      commands: presetCommands(),
    );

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
    setRepo(servers: [sampleServer()]);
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
    await expectLater(
      ServerRepo.instance
          .upsert(Server(id: 'x', name: 'x', host: 'h', username: 'u')),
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

  testWidgets('tekan Simpan dua kali: server baru hanya dicipta sekali',
      (t) async {
    slowStorage(t);
    setRepo();
    await t.pumpWidget(const App());
    await t.tap(find.byIcon(Icons.add));
    await t.pumpAndSettle();
    final f = find.byType(TextFormField);
    await t.enterText(f.at(0), 'A'); // nama
    await t.enterText(f.at(1), 'h'); // host
    await t.enterText(f.at(3), 'u'); // username
    await t.enterText(f.at(4), 'p'); // password
    await t.ensureVisible(find.text('Simpan'));
    await t.tap(find.text('Simpan'));
    await t.pump(const Duration(milliseconds: 30));
    await t.tap(find.text('Simpan'), warnIfMissed: false);
    await t.pumpAndSettle();
    expect(ServerRepo.instance.servers, hasLength(1));
    expect(find.text('SSH Butang'), findsOneWidget); // skrin utama kekal
  });

  testWidgets('tekan Simpan dua kali: arahan baru hanya dicipta sekali',
      (t) async {
    slowStorage(t);
    setRepo(servers: [sampleServer()]);
    final before = ServerRepo.instance.servers.single.commands.length;
    await t.pumpWidget(const App());
    await t.tap(find.text('VPS Ujian'));
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.add));
    await t.pumpAndSettle();
    final f = find.byType(TextFormField);
    await t.enterText(f.at(0), 'Deploy');
    await t.enterText(f.at(1), 'echo ok');
    await t.tap(find.text('Simpan'));
    await t.pump(const Duration(milliseconds: 30));
    await t.tap(find.text('Simpan'), warnIfMissed: false);
    await t.pumpAndSettle();
    expect(ServerRepo.instance.servers.single.commands, hasLength(before + 1));
    expect(find.text('Deploy'), findsOneWidget); // skrin butang arahan kekal
  });

  testWidgets('port di luar 1–65535 ditolak', (t) async {
    setRepo();
    await t.pumpWidget(const App());
    await t.tap(find.byIcon(Icons.add));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField).at(2), '99999');
    await t.ensureVisible(find.text('Simpan'));
    await t.tap(find.text('Simpan'));
    await t.pump();
    expect(find.text('Port 1–65535'), findsOneWidget);
    expect(ServerRepo.instance.servers, isEmpty);
  });

  test('validatePort', () {
    expect(validatePort('22'), isNull);
    expect(validatePort(' 65535 '), isNull);
    for (final v in ['0', '-5', '65536', 'abc', '', null]) {
      expect(validatePort(v), isNotNull, reason: '$v');
    }
  });

  test('keepTail: potong pada permulaan baris, simpan bahagian akhir', () {
    expect(keepTail('pendek', 100), isNull);
    final text = List.generate(1000, (i) => 'baris $i').join('\n');
    final tail = keepTail(text, 500)!;
    expect(tail.length, lessThanOrEqualTo(500));
    expect(tail, startsWith('baris '));
    expect(tail, endsWith('baris 999'));
    expect(keepTail('x' * 1000, 10), 'x' * 10); // tiada baris baru
  });

  testWidgets('simpanan gagal: senarai dalam memori dipulihkan', (t) async {
    failingStorage(t);
    final original = sampleServer();
    setRepo(servers: [original]);
    final repo = ServerRepo.instance;

    await expectLater(
      repo.upsert(Server(id: 'baru', name: 'B', host: 'h', username: 'u')),
      throwsA(isA<PlatformException>()),
    );
    expect(repo.servers, [original]);

    final edited = Server(id: 's1', name: 'Nama baru', host: 'h', username: 'u');
    await expectLater(repo.upsert(edited), throwsA(isA<PlatformException>()));
    expect(repo.servers.single, same(original));

    await expectLater(repo.remove('s1'), throwsA(isA<PlatformException>()));
    expect(repo.servers, [original]);
  });

  testWidgets('simpanan gagal di borang: mesej dipapar, tiada server hantu',
      (t) async {
    failingStorage(t);
    setRepo();
    await t.pumpWidget(const App());
    await t.tap(find.byIcon(Icons.add));
    await t.pumpAndSettle();
    final f = find.byType(TextFormField);
    await t.enterText(f.at(0), 'A');
    await t.enterText(f.at(1), 'h');
    await t.enterText(f.at(3), 'u');
    await t.enterText(f.at(4), 'p');
    await t.ensureVisible(find.text('Simpan'));
    for (var i = 0; i < 2; i++) {
      await t.tap(find.text('Simpan'));
      await t.pumpAndSettle();
    }
    expect(find.textContaining('Gagal simpan'), findsWidgets);
    expect(find.text('Server Baru'), findsOneWidget); // borang kekal terbuka
    expect(ServerRepo.instance.servers, isEmpty);
  });
}
