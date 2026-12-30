import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'profile_sync.dart';

enum AppLanguagePreference { system, english, bulgarian }

/// Persists optional locale override; `null` [locale] means follow the device.
class LocaleSettings {
  LocaleSettings._();

  static const _prefKey = 'app_language_override';

  static final ValueNotifier<Locale?> locale = ValueNotifier<Locale?>(null);

  static AppLanguagePreference _preference = AppLanguagePreference.system;

  static AppLanguagePreference get preference => _preference;

  static Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = (p.getString(_prefKey) ?? '').toLowerCase().trim();
      switch (raw) {
        case 'en':
          _preference = AppLanguagePreference.english;
          locale.value = const Locale('en');
          break;
        case 'bg':
          _preference = AppLanguagePreference.bulgarian;
          locale.value = const Locale('bg');
          break;
        default:
          _preference = AppLanguagePreference.system;
          locale.value = null;
      }
    } catch (_) {
      _preference = AppLanguagePreference.system;
      locale.value = null;
    }
  }

  static const _column = 'selected_language';

  static String get _code => switch (_preference) {
    AppLanguagePreference.system => '',
    AppLanguagePreference.english => 'en',
    AppLanguagePreference.bulgarian => 'bg',
  };

  /// The user's own choice: applied now and kept in their profile.
  static Future<void> choose(AppLanguagePreference pref) async {
    await setPreference(pref);
    await ProfileSync.push(_column, _code);
  }

  /// The value from the user's profile. Null means never chosen there; an
  /// empty text means "follow the phone".
  static Future<void> applyRemote(dynamic raw) async {
    if (await ProfileSync.isPending(_column)) {
      await ProfileSync.push(_column, _code);
      return;
    }
    if (raw == null) return;
    await setPreference(switch (raw.toString().trim().toLowerCase()) {
      'bg' => AppLanguagePreference.bulgarian,
      'en' => AppLanguagePreference.english,
      _ => AppLanguagePreference.system,
    });
  }

  /// Applies [pref] on this phone only.
  static Future<void> setPreference(AppLanguagePreference pref) async {
    _preference = pref;
    switch (pref) {
      case AppLanguagePreference.system:
        locale.value = null;
        await _persist('');
        break;
      case AppLanguagePreference.english:
        locale.value = const Locale('en');
        await _persist('en');
        break;
      case AppLanguagePreference.bulgarian:
        locale.value = const Locale('bg');
        await _persist('bg');
        break;
    }
  }

  static Future<void> _persist(String code) async {
    try {
      final p = await SharedPreferences.getInstance();
      if (code.isEmpty) {
        await p.remove(_prefKey);
      } else {
        await p.setString(_prefKey, code);
      }
    } catch (_) {}
  }
}
