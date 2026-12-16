import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'models.dart';

/// Simpan semua server (termasuk password/key) dalam Android Keystore
/// melalui flutter_secure_storage — bukan plain text.
class ServerRepo extends ChangeNotifier {
  ServerRepo._();
  static final instance = ServerRepo._();

  static const _key = 'servers_v1';
  final _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  List<Server> servers = [];
  bool loaded = false;

  /// Ralat semasa baca storage. Selagi ini bukan null, app TIDAK akan
  /// menyimpan apa-apa supaya data asal tidak ditulis ganti.
  String? loadError;

  Future<void> load() async {
    loaded = false;
    loadError = null;
    notifyListeners();
    try {
      final raw = await _storage.read(key: _key);
      servers = raw == null
          ? []
          : (jsonDecode(raw) as List)
              .map((e) => Server.fromJson(Map<String, dynamic>.from(e)))
              .toList();
    } catch (e) {
      debugPrint('Gagal baca storage: $e');
      servers = [];
      loadError = '$e';
    }
    loaded = true;
    notifyListeners();
  }

  /// Padam semua data tersimpan (guna hanya bila storage rosak).
  Future<void> resetStorage() async {
    try {
      await _storage.deleteAll();
    } catch (e) {
      debugPrint('Gagal padam storage: $e');
    }
    servers = [];
    loadError = null;
    loaded = true;
    notifyListeners();
  }

  void _ensureWritable() {
    if (!loaded || loadError != null) {
      throw StateError(
          'Storage belum dibaca dengan betul — simpanan dibatalkan.');
    }
  }

  Future<void> _save() async {
    await _storage.write(
      key: _key,
      value: jsonEncode(servers.map((s) => s.toJson()).toList()),
    );
    notifyListeners();
  }

  Server? byId(String id) {
    for (final s in servers) {
      if (s.id == id) return s;
    }
    return null;
  }

  /// Ubah senarai dan simpan. Jika simpanan gagal, senarai dalam memori
  /// dipulihkan supaya ia sentiasa sama dengan yang tersimpan.
  Future<void> _change(void Function(List<Server> list) edit) async {
    _ensureWritable();
    final before = List<Server>.of(servers);
    edit(servers);
    try {
      await _save();
    } catch (_) {
      servers = before;
      rethrow;
    }
  }

  Future<void> upsert(Server s) => _change((list) {
        final i = list.indexWhere((e) => e.id == s.id);
        if (i >= 0) {
          list[i] = s;
        } else {
          list.add(s);
        }
      });

  Future<void> remove(String id) =>
      _change((list) => list.removeWhere((s) => s.id == id));
}
