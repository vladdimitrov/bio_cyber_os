import 'package:bio_cyber_os/core/security/auth_link_error.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('an expired link asks for a new one', () {
    final e = AuthException(
      'Email link is invalid or has expired',
      statusCode: 'otp_expired',
      code: 'access_denied',
    );
    expect(authLinkErrorMessage(e), contains('expired'));
  });

  test('a link requested elsewhere is explained', () {
    final e = AuthException(
      'Code verifier could not be found in local storage.',
    );
    expect(authLinkErrorMessage(e), contains('device'));
  });

  test('other errors stay silent', () {
    expect(authLinkErrorMessage(AuthException('Network error')), isNull);
    expect(authLinkErrorMessage(StateError('x')), isNull);
  });
}
