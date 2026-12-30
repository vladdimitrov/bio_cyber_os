import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'profile_sync.dart';

class NotificationSettings {
  NotificationSettings._();

  static const _prefKey = 'notifications_enabled';
  static const _column = 'notifications_enabled';
  static final ValueNotifier<bool> enabled = ValueNotifier<bool>(false);

  static bool _loaded = false;

  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final p = await SharedPreferences.getInstance();
      enabled.value = p.getBool(_prefKey) ?? false;
    } catch (_) {
      enabled.value = false;
    }
  }

  /// The user's own choice: kept on the phone and in their profile.
  static Future<void> setEnabled(bool next) async {
    await _setLocal(next);
    await ProfileSync.push(_column, next);
  }

  /// The value from the user's profile. Null means it was never chosen there,
  /// which is not the same as switched off.
  static Future<void> applyRemote(dynamic raw) async {
    await load();
    if (await ProfileSync.isPending(_column)) {
      await ProfileSync.push(_column, enabled.value);
      return;
    }
    final next = switch (raw) {
      null => null,
      bool b => b,
      num n => n != 0,
      _ => raw.toString().toLowerCase() == 'true',
    };
    if (next != null && next != enabled.value) await _setLocal(next);
  }

  static Future<void> _setLocal(bool next) async {
    enabled.value = next;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(_prefKey, next);
    } catch (_) {}
  }
}
