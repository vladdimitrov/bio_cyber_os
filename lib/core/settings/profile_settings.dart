import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'locale_settings.dart';
import 'notification_settings.dart';
import 'profile_sync.dart';

/// Body measurements that should be available before first render.
///
/// - Local source of truth is SharedPreferences for instant startup.
/// - Supabase hydration is best-effort and skipped when logged out.
///
/// Language and notifications live in [LocaleSettings] and
/// [NotificationSettings] only, so there is a single stored value for each.
class ProfileSettings {
  ProfileSettings._();

  static const _kPrefHeightCm = 'profile_height_cm';
  static const _kPrefWeightKg = 'profile_weight_kg';
  static const _kPrefAge = 'profile_age';

  static final ValueNotifier<double?> heightCm = ValueNotifier<double?>(null);
  static final ValueNotifier<double?> weightKg = ValueNotifier<double?>(null);
  static final ValueNotifier<int?> age = ValueNotifier<int?>(null);

  static bool _loadedLocal = false;

  static double? _parseOptionalDouble(String v) {
    final t = v.trim().replaceAll(',', '.');
    if (t.isEmpty) return null;
    return double.tryParse(t);
  }

  static Future<void> loadLocal() async {
    if (_loadedLocal) return;
    _loadedLocal = true;
    try {
      final p = await SharedPreferences.getInstance();
      heightCm.value = _parseOptionalDouble(p.getString(_kPrefHeightCm) ?? '');
      weightKg.value = _parseOptionalDouble(p.getString(_kPrefWeightKg) ?? '');
      age.value = int.tryParse((p.getString(_kPrefAge) ?? '').trim());
    } catch (e) {
      debugPrint('Loading profile values failed: $e');
    }
  }

  static Future<void> setLocal({
    double? heightCm,
    double? weightKg,
    int? age,
  }) async {
    ProfileSettings.heightCm.value = heightCm;
    ProfileSettings.weightKg.value = weightKg;
    ProfileSettings.age.value = age;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_kPrefHeightCm, heightCm?.toString() ?? '');
      await p.setString(_kPrefWeightKg, weightKg?.toString() ?? '');
      await p.setString(_kPrefAge, age?.toString() ?? '');
    } catch (e) {
      debugPrint('Saving profile values failed: $e');
    }
  }

  /// Forgets the signed-out user, so the next person on this phone neither
  /// sees these values nor saves them to their own account.
  static Future<void> clear() async {
    await setLocal();
    await ProfileSync.clearPending();
  }

  /// Applies `selected_language` and `notifications_enabled` from a profile row.
  static Future<void> applyRemotePreferences(Map<String, dynamic> row) async {
    await LocaleSettings.applyRemote(row['selected_language']);
    await NotificationSettings.applyRemote(row['notifications_enabled']);
  }

  /// Best-effort remote hydration. Also updates local prefs.
  static Future<Map<String, dynamic>?> hydrateFromSupabase() async {
    final client = Supabase.instance.client;
    final uid = client.auth.currentUser?.id;
    if (uid == null) {
      return null;
    }
    try {
      final row = await client
          .from('profiles')
          .select(
            'height_cm, weight_kg, age, selected_language, notifications_enabled',
          )
          .eq('id', uid)
          .maybeSingle();
      if (row == null || client.auth.currentUser?.id != uid) return null;
      final h = row['height_cm'];
      final w = row['weight_kg'];
      final hCm = h is num ? h.toDouble() : double.tryParse('$h');
      final wKg = w is num ? w.toDouble() : double.tryParse('$w');
      // Local fallback: never wipe local cached values with nulls from Supabase.
      await setLocal(
        heightCm: hCm ?? heightCm.value,
        weightKg: wKg ?? weightKg.value,
        age: int.tryParse('${row['age']}') ?? age.value,
      );
      await applyRemotePreferences(row);

      return Map<String, dynamic>.from(row);
    } catch (_) {}
    return null;
  }

  /// Ensure a row exists for the current user.
  ///
  /// This is safe to call after login/biometric restore. It never blocks app
  /// navigation; failures are swallowed (but can be logged by callers).
  static Future<void> ensureRemoteProfileRow() async {
    final client = Supabase.instance.client;
    final uid = client.auth.currentUser?.id;
    if (uid == null) return;
    try {
      await client.from('profiles').upsert({'id': uid}, onConflict: 'id');
    } catch (_) {}
  }
}
