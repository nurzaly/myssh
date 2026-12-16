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

  Future<void> upsert(Server s) async {
    _ensureWritable();
    final i = servers.indexWhere((e) => e.id == s.id);
    if (i >= 0) {
      servers[i] = s;
    } else {
      servers.add(s);
    }
    await _save();
  }

  Future<void> remove(String id) async {
    _ensureWritable();
    servers.removeWhere((s) => s.id == id);
    await _save();
  }
}
