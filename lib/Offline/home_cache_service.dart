import 'dart:convert';
import 'package:hive_flutter/hive_flutter.dart';

class HomeCacheService {
  HomeCacheService._();
  static final HomeCacheService instance = HomeCacheService._();

  static const String _boxName = 'cached_home_data';
  static const String _keyUser = 'user';
  static const String _keyHome = 'home';

  Box get _box => Hive.box(_boxName);

  // ==================== USER ====================
  Future<void> saveUser(Map<String, dynamic> user) async {
    await _box.put(_keyUser, jsonEncode({
      ...user,
      'cached_at': DateTime.now().toIso8601String(),
    }));
  }

  Map<String, dynamic>? loadUser() {
    final raw = _box.get(_keyUser);
    if (raw == null) return null;
    try {
      return jsonDecode(raw as String) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  // ==================== HOME DATA ====================
  Future<void> saveHomeData(Map<String, dynamic> data) async {
    await _box.put(_keyHome, jsonEncode({
      ...data,
      'cached_at': DateTime.now().toIso8601String(),
    }));
  }

  Map<String, dynamic>? loadHomeData() {
    final raw = _box.get(_keyHome);
    if (raw == null) return null;
    try {
      return jsonDecode(raw as String) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  Future<void> clear() async => _box.clear();
}