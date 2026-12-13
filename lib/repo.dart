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

  Future<void> load() async {
    try {
      final raw = await _storage.read(key: _key);
      if (raw != null) {
        servers = (jsonDecode(raw) as List)
            .map((e) => Server.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      }
    } catch (e) {
      debugPrint('Gagal baca storage: $e');
    }
    loaded = true;
    notifyListeners();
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
    final i = servers.indexWhere((e) => e.id == s.id);
    if (i >= 0) {
      servers[i] = s;
    } else {
      servers.add(s);
    }
    await _save();
  }

  Future<void> remove(String id) async {
    servers.removeWhere((s) => s.id == id);
    await _save();
  }
}
