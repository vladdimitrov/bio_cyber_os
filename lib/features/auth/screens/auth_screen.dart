import '../../../core/widgets/cyber_panel.dart';
import '../../../core/widgets/cyber_ui.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../app_shell.dart';
import '../../../core/security/auth_credentials_vault.dart';
import '../../../core/security/biometric_auth_service.dart';
import '../../../core/settings/profile_settings.dart';
import '../../../core/theme/app_colors.dart';
import 'forgot_password_screen.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _username = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirmPassword = TextEditingController();
  bool _isLogin = true;
  bool _busy = false;
  bool _showPassword = false;

  /// Biometrics are switched on in settings.
  bool _biometricEnabled = false;

  /// Biometrics are on and credentials are stored, so quick sign-in works.
  bool _biometricLinked = false;

  @override
  void initState() {
    super.initState();
    unawaited(_checkVault());
  }

  Future<void> _checkVault() async {
    var enabled = false;
    var linked = false;
    try {
      enabled = await BiometricAuthService.isEnabled();
      linked = enabled && await AuthCredentialsVault.hasSavedCredentials();
    } catch (e) {
      debugPrint('Credential vault check failed: $e');
    }
    if (!mounted) return;
    setState(() {
      _biometricEnabled = enabled;
      _biometricLinked = linked;
    });
  }

  /// Best effort: a storage failure must not turn a successful sign-in into an error.
  Future<void> _saveCredentials(String email, String password) async {
    try {
      await AuthCredentialsVault.saveIfEnabled(email, password);
    } catch (e) {
      debugPrint('Saving credentials failed: $e');
    }
  }

  static const _kLinkBiometricsSnack =
      'Please login manually once to link biometrics.';
  static const _kEnableBiometricsSnack =
      'To sign in with biometrics, turn them on in Settings, then login manually once.';
  static const _kSecurityKeyExpiredSnack =
      'Security key expired. Please login manually once to refresh.';

  Future<void> _onBiometricButtonPressed() async {
    if (_busy || !mounted) return;
    await _checkVault();
    if (!mounted) return;
    if (!_biometricLinked) {
      _showGoldSnack(
        _biometricEnabled ? _kLinkBiometricsSnack : _kEnableBiometricsSnack,
      );
      return;
    }
    try {
      await _biometricLoginFromVault();
    } catch (e, st) {
      debugPrint('DEBUG: _onBiometricButtonPressed: $e $st');
      if (mounted) _showBiometricDiagnosticSnack(e);
    }
  }

  /// On-device diagnostic (Huawei / no adb): shows full exception text.
  void _showBiometricDiagnosticSnack(Object e) {
    if (!mounted) return;
    final msg = 'Error: ${e.toString()}';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          msg,
          style: const TextStyle(
            color: AppColors.cyberGold,
            fontFamily: 'monospace',
            fontSize: 12,
          ),
        ),
        backgroundColor: Colors.black87,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 12),
      ),
    );
  }

  /// [local_auth] → read vault → Supabase password sign-in (vault non-empty; no auto-prompt).
  Future<void> _biometricLoginFromVault() async {
    if (!mounted) return;
    try {
      final localAuth = LocalAuthentication();
      final canCheck = await localAuth.canCheckBiometrics;
      final supported = await localAuth.isDeviceSupported();
      debugPrint(
        'DEBUG: AuthScreen._biometricLoginFromVault pre-check '
        'canCheckBiometrics=$canCheck isDeviceSupported=$supported',
      );
      if (!canCheck && !supported) return;

      final types = await localAuth.getAvailableBiometrics();
      if (types.isEmpty) return;

      final ok = await localAuth.authenticate(
        localizedReason: 'Authenticate to sign in to Bio-Cyber OS',
        options: const AuthenticationOptions(
          biometricOnly: true,
          stickyAuth: true,
          useErrorDialogs: true,
        ),
      );
      if (!mounted) return;
      if (!ok) {
        debugPrint(
          'DEBUG: AuthScreen._biometricLoginFromVault: local_auth canceled or failed',
        );
        return;
      }

      // Gold spinner while Supabase runs (after biometric sheet closes).
      setState(() => _busy = true);
      try {
        final creds = await AuthCredentialsVault.read();
        final email = creds.email?.trim() ?? '';
        final password = creds.password ?? '';
        if (email.isEmpty || password.isEmpty) {
          debugPrint(
            'DEBUG: AuthScreen._biometricLoginFromVault: vault empty after biometric OK',
          );
          if (!mounted) return;
          setState(() => _biometricLinked = false);
          _showGoldSnack(_kSecurityKeyExpiredSnack);
          return;
        }

        final supabase = Supabase.instance.client;
        final response = await supabase.auth.signInWithPassword(
          email: email,
          password: password,
        );

        final session = response.session;
        if (session == null) {
          debugPrint(
            'DEBUG: AuthScreen._biometricLoginFromVault: signInWithPassword returned null session',
          );
          if (!mounted) return;
          _showBiometricDiagnosticSnack(
            StateError(
              'Sign-in did not return a session. Check your password and try again.',
            ),
          );
          return;
        }

        await ProfileSettings.ensureRemoteProfileRow();
        await _saveCredentials(email, password);
        if (!mounted) return;
        _goToApp();
      } on AuthException catch (e) {
        debugPrint(
          'DEBUG: AuthScreen._biometricLoginFromVault AuthException: ${e.message}',
        );
        if (!mounted) return;
        _showBiometricDiagnosticSnack(e);
      } catch (e, st) {
        debugPrint(
          'DEBUG: AuthScreen._biometricLoginFromVault sign-in error: $e $st',
        );
        if (!mounted) return;
        _showBiometricDiagnosticSnack(e);
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    } on PlatformException catch (e, st) {
      debugPrint(
        'DEBUG: AuthScreen._biometricLoginFromVault PlatformException: $e $st',
      );
      if (mounted) {
        _showBiometricDiagnosticSnack(e);
      }
    } catch (e, st) {
      debugPrint('DEBUG: AuthScreen._biometricLoginFromVault error: $e $st');
      if (mounted) {
        _showBiometricDiagnosticSnack(e);
      }
    }
  }

  void _showGoldSnack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(
            color: AppColors.cyberGold,
            fontFamily: 'monospace',
          ),
        ),
        backgroundColor: Colors.black87,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  static const _logoAsset = 'assets/images/heart_logo_transparent.png';
  void _goToApp() {
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pushAndRemoveUntil<void>(
      MaterialPageRoute<void>(builder: (_) => AppShell(key: AppShell.shellKey)),
      (_) => false,
    );
  }

  @override
  void dispose() {
    _username.dispose();
    _email.dispose();
    _password.dispose();
    _confirmPassword.dispose();
    super.dispose();
  }

  void _showError(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: Colors.redAccent),
    );
  }

  bool _isStrongPassword(String p) {
    // At least 8 chars, 1 uppercase, 1 number.
    final okLen = p.length >= 8;
    final hasUpper = RegExp(r'[A-Z]').hasMatch(p);
    final hasDigit = RegExp(r'\d').hasMatch(p);
    return okLen && hasUpper && hasDigit;
  }

  Future<void> _submit() async {
    final email = _email.text.trim();
    final password = _password.text;
    final confirm = _confirmPassword.text;
    final usernameRaw = _username.text.trim();

    if (email.isEmpty || password.isEmpty) {
      _showError('Email and Password are required.');
      return;
    }

    if (!_isLogin) {
      if (password != confirm) {
        _showError('Passwords do not match.');
        return;
      }
      if (!_isStrongPassword(password)) {
        _showError(
          'Password must be at least 8 characters, include 1 uppercase letter, and 1 number.',
        );
        return;
      }
    }

    setState(() => _busy = true);
    try {
      if (_isLogin) {
        final res = await Supabase.instance.client.auth.signInWithPassword(
          email: email,
          password: password,
        );
        final session = res.session;
        final user = res.user ?? session?.user;
        if (session == null || user == null) {
          if (!mounted) return;
          _showError('Sign-in did not return a valid session. Try again.');
          return;
        }
        await ProfileSettings.ensureRemoteProfileRow();
        await _saveCredentials(email, password);
        if (!mounted) return;
        _goToApp();
      } else {
        final generatedUsername = usernameRaw.isNotEmpty
            ? usernameRaw
            : (email.contains('@') ? email.split('@').first : email);
        await Supabase.instance.client.auth.signUp(
          email: email,
          password: password,
          data: {'username': generatedUsername},
        );
        if (!mounted) return;
        // Depending on Supabase auth settings, signUp may require email confirmation
        // and not create an active session immediately.
        final session = Supabase.instance.client.auth.currentSession;
        if (session == null) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Account created. Please check your email to confirm, then log in.',
              ),
              backgroundColor: Colors.redAccent,
            ),
          );
          return;
        }
        await ProfileSettings.ensureRemoteProfileRow();
        await _saveCredentials(email, password);
        if (!mounted) return;
        _goToApp();
      }
    } on AuthException catch (e) {
      if (!mounted) return;
      final m = e.message.toLowerCase();
      if (m.contains('already') &&
          (m.contains('registered') || m.contains('exists'))) {
        _showError('An account with this email already exists. Please Log In.');
      } else {
        _showError(e.message);
      }
    } catch (e) {
      if (!mounted) return;
      _showError(e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    String t(String en, String bg) => cyberTr(context, en, bg);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Image.asset(_logoAsset, height: 112, fit: BoxFit.contain),
                  const SizedBox(height: 12),
                  Text(
                    'BIO CYBER OS',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 24),
                  CyberPanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SegmentedButton<bool>(
                          segments: [
                            ButtonSegment(
                              value: true,
                              label: Text(t('Sign in', 'Вход')),
                            ),
                            ButtonSegment(
                              value: false,
                              label: Text(t('Register', 'Регистрация')),
                            ),
                          ],
                          selected: {_isLogin},
                          onSelectionChanged: _busy
                              ? null
                              : (v) => setState(() => _isLogin = v.first),
                        ),
                        const SizedBox(height: 20),
                        if (!_isLogin) ...[
                          CyberTextField(
                            controller: _username,
                            label: t('Username (optional)', 'Име (по избор)'),
                            icon: Icons.person_outline,
                            enabled: !_busy,
                          ),
                          const SizedBox(height: 12),
                        ],
                        CyberTextField(
                          controller: _email,
                          label: t('Email', 'Имейл'),
                          icon: Icons.mail_outline,
                          keyboardType: TextInputType.emailAddress,
                          enabled: !_busy,
                        ),
                        const SizedBox(height: 12),
                        CyberTextField(
                          controller: _password,
                          label: t('Password', 'Парола'),
                          icon: Icons.lock_outline,
                          obscure: !_showPassword,
                          enabled: !_busy,
                          suffix: IconButton(
                            tooltip: t(
                              'Show or hide password',
                              'Покажи или скрий паролата',
                            ),
                            icon: Icon(
                              _showPassword
                                  ? Icons.visibility_off
                                  : Icons.visibility,
                            ),
                            onPressed: () =>
                                setState(() => _showPassword = !_showPassword),
                          ),
                          onSubmitted: (_) {
                            if (!_busy && _isLogin) _submit();
                          },
                        ),
                        if (!_isLogin) ...[
                          const SizedBox(height: 12),
                          CyberTextField(
                            controller: _confirmPassword,
                            label: t('Confirm password', 'Потвърди паролата'),
                            obscure: !_showPassword,
                            enabled: !_busy,
                            onSubmitted: (_) {
                              if (!_busy) _submit();
                            },
                          ),
                        ],
                        if (_isLogin)
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: _busy
                                  ? null
                                  : () => Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) =>
                                            const ForgotPasswordScreen(),
                                      ),
                                    ),
                              child: Text(
                                t('Forgot password?', 'Забравена парола?'),
                              ),
                            ),
                          ),
                        const SizedBox(height: 12),
                        CyberButton(
                          label: _isLogin
                              ? t('Sign in', 'Вход')
                              : t('Create account', 'Създай профил'),
                          onPressed: _submit,
                          busy: _busy,
                          icon: Icons.arrow_forward,
                        ),
                        if (_isLogin) ...[
                          const SizedBox(height: 12),
                          CyberButton(
                            label: t('Biometric sign-in', 'Биометричен вход'),
                            primary: false,
                            icon: Icons.fingerprint,
                            onPressed: _busy ? null : _onBiometricButtonPressed,
                          ),
                          if (!_biometricLinked)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(
                                _biometricEnabled
                                    ? _kLinkBiometricsSnack
                                    : _kEnableBiometricsSnack,
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
