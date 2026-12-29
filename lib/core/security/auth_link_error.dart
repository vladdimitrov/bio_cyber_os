import 'package:supabase_flutter/supabase_flutter.dart';

/// User-facing text when an emailed auth link failed, or null for other auth
/// errors (e.g. a background token refresh), which should not interrupt.
String? authLinkErrorMessage(Object error) {
  if (error is! AuthException) return null;
  // Link errors carry `error_code` in statusCode and `error` in code.
  if (error.statusCode == 'otp_expired' || error.code == 'access_denied') {
    return 'This link has expired or was already used. Please request a new one.';
  }
  // PKCE: the link only works in the app that requested it.
  if (error.message.startsWith('Code verifier could not be found')) {
    return 'Open the link on the device where you requested it, or request a new one here.';
  }
  return null;
}
