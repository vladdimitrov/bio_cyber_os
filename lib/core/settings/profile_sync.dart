import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Saves a single setting to the user's `profiles` row.
///
/// A change that has not reached the server is remembered, so the next profile
/// download does not put the old value back.
class ProfileSync {
  ProfileSync._();

  static String _pendingKey(String column) => 'profile_pending_$column';

  static Future<void> push(String column, Object? value) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(_pendingKey(column), true);
      final client = Supabase.instance.client;
      final uid = client.auth.currentUser?.id;
      if (uid == null) return;
      await client.from('profiles').upsert({
        'id': uid,
        column: value,
      }, onConflict: 'id');
      await p.remove(_pendingKey(column));
    } catch (_) {
      // Stays pending; sent again when the profile is next loaded.
    }
  }

  static Future<bool> isPending(String column) async {
    final p = await SharedPreferences.getInstance();
    return p.getBool(_pendingKey(column)) ?? false;
  }

  static Future<void> clearPending() async {
    final p = await SharedPreferences.getInstance();
    for (final k in p.getKeys().toList()) {
      if (k.startsWith(_pendingKey(''))) await p.remove(k);
    }
  }
}
