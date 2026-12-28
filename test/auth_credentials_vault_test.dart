import 'package:bio_cyber_os/core/security/auth_credentials_vault.dart';
import 'package:bio_cyber_os/core/security/biometric_auth_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('nothing is stored while biometrics are off', () async {
    await AuthCredentialsVault.saveIfEnabled('a@example.com', 'Secret123');
    expect(await AuthCredentialsVault.hasSavedCredentials(), isFalse);
  });

  test('stored with biometrics on, and kept on sign-out', () async {
    await BiometricAuthService.setEnabled(true);
    await AuthCredentialsVault.saveIfEnabled(' a@example.com ', 'Secret123');
    await AuthCredentialsVault.clearUnlessEnabled();

    final saved = await AuthCredentialsVault.read();
    expect(saved.email, 'a@example.com');
    expect(saved.password, 'Secret123');
  });

  test('wiped on sign-out once biometrics are off', () async {
    await BiometricAuthService.setEnabled(true);
    await AuthCredentialsVault.saveIfEnabled('a@example.com', 'Secret123');
    await BiometricAuthService.setEnabled(false);
    await AuthCredentialsVault.clearUnlessEnabled();
    expect(await AuthCredentialsVault.hasSavedCredentials(), isFalse);
  });
}
