import 'dart:io' show File, Platform;

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

import 'biometric_auth_service.dart';

/// Email/password for optional biometric quick sign-in.
///
/// Stored only while the user has biometrics enabled in settings, and only in
/// [FlutterSecureStorage] (Android Keystore / iOS Keychain). Never write these
/// values to a file or encrypt them with a key that ships in the app.
class AuthCredentialsVault {
  AuthCredentialsVault._();

  static const _kEmail = 'bio_auth_biometric_email';
  static const _kPassword = 'bio_auth_biometric_password';

  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  /// Saves credentials if biometrics are enabled; otherwise makes sure nothing
  /// is left stored.
  static Future<void> saveIfEnabled(String email, String password) async {
    if (kIsWeb || !await BiometricAuthService.isEnabled()) {
      await clear();
      return;
    }
    await _storage.write(key: _kEmail, value: email.trim());
    await _storage.write(key: _kPassword, value: password);
  }

  static Future<({String? email, String? password})> read() async {
    final email = await _storage.read(key: _kEmail);
    final password = await _storage.read(key: _kPassword);
    return (email: email, password: password);
  }

  static Future<bool> hasSavedCredentials() async {
    final r = await read();
    return (r.email ?? '').trim().isNotEmpty && (r.password ?? '').isNotEmpty;
  }

  static Future<void> clear() async {
    await _storage.delete(key: _kEmail);
    await _storage.delete(key: _kPassword);
  }

  /// Sign-out: keeps credentials only for users who opted in to biometrics.
  static Future<void> clearUnlessEnabled() async {
    if (!await BiometricAuthService.isEnabled()) await clear();
  }

  /// Startup clean-up of data left by versions that stored the password in a
  /// file encrypted with a hard-coded key, duplicated the refresh token, and
  /// wrote profile data to a debug log.
  static Future<void> purgeLegacyData() async {
    if (kIsWeb) return;
    try {
      await clearUnlessEnabled();
      await _storage.delete(key: 'sb_refresh_token');
    } catch (e) {
      debugPrint('Legacy secure storage clean-up failed: $e');
    }
    try {
      final support = await getApplicationSupportDirectory();
      await _deleteIfExists('${support.path}/debug-be15d7.log');
      if (Platform.isAndroid) {
        final docs = await getApplicationDocumentsDirectory();
        await _deleteIfExists('${docs.path}/cyber_vault.json');
        await _deleteIfExists('${docs.path}/.cyber_vault.json.tmp');
      }
    } catch (e) {
      debugPrint('Legacy file clean-up failed: $e');
    }
  }

  static Future<void> _deleteIfExists(String path) async {
    final file = File(path);
    if (await file.exists()) await file.delete();
  }
}
