import '../../../core/widgets/cyber_panel.dart';
import '../../../core/widgets/cyber_ui.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../app_shell.dart';
import '../../../core/security/auth_credentials_vault.dart';

class UpdatePasswordScreen extends StatefulWidget {
  const UpdatePasswordScreen({super.key});

  @override
  State<UpdatePasswordScreen> createState() => _UpdatePasswordScreenState();
}

class _UpdatePasswordScreenState extends State<UpdatePasswordScreen> {
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _showPassword = false;
  final String _accountEmail =
      Supabase.instance.client.auth.currentUser?.email ?? '';
  bool _busy = false;

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _showSnack(String msg, {Color? color}) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(msg), backgroundColor: color));
  }

  bool _isStrongPassword(String p) {
    final okLen = p.length >= 8;
    final hasUpper = RegExp(r'[A-Z]').hasMatch(p);
    final hasDigit = RegExp(r'\d').hasMatch(p);
    return okLen && hasUpper && hasDigit;
  }

  Future<void> _updatePassword() async {
    final p = _password.text;
    final c = _confirm.text;
    if (p.isEmpty) {
      _showSnack('New password is required.', color: Colors.redAccent);
      return;
    }
    if (p != c) {
      _showSnack('Passwords do not match.', color: Colors.redAccent);
      return;
    }
    if (!_isStrongPassword(p)) {
      _showSnack(
        'Password must be at least 8 characters, include 1 uppercase letter, and 1 number.',
        color: Colors.redAccent,
      );
      return;
    }

    setState(() => _busy = true);
    try {
      await Supabase.instance.client.auth.updateUser(
        UserAttributes(password: p),
      );
      // Replace the password stored for biometric sign-in, which is now stale.
      try {
        if (_accountEmail.isEmpty) {
          await AuthCredentialsVault.clear();
        } else {
          await AuthCredentialsVault.saveIfEnabled(_accountEmail, p);
        }
      } catch (e) {
        debugPrint('Updating stored credentials failed: $e');
      }
      if (!mounted) return;
      _showSnack('Password updated.', color: Colors.green);
      await Future<void>.delayed(const Duration(milliseconds: 400));
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        // The emailed link already signed the user in.
        MaterialPageRoute(builder: (_) => AppShell(key: AppShell.shellKey)),
        (route) => false,
      );
    } on AuthException catch (e) {
      if (!mounted) return;
      _showSnack(e.message, color: Colors.redAccent);
    } catch (e) {
      if (!mounted) return;
      _showSnack(e.toString(), color: Colors.redAccent);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    String t(String en, String bg) => cyberTr(context, en, bg);
    return Scaffold(
      appBar: AppBar(title: Text(t('Update password', 'Нова парола'))),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: CyberPanel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Icon(
                      Icons.lock_reset,
                      size: 40,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(height: 20),
                    if (_accountEmail.isNotEmpty) Text(_accountEmail),
                    CyberTextField(
                      controller: _password,
                      label: t('New password', 'Нова парола'),
                      obscure: !_showPassword,
                      enabled: !_busy,
                      suffix: IconButton(
                        icon: Icon(
                          _showPassword
                              ? Icons.visibility_off
                              : Icons.visibility,
                        ),
                        onPressed: () =>
                            setState(() => _showPassword = !_showPassword),
                      ),
                    ),
                    const SizedBox(height: 12),
                    CyberTextField(
                      controller: _confirm,
                      label: t('Confirm password', 'Потвърди паролата'),
                      obscure: !_showPassword,
                      enabled: !_busy,
                      onSubmitted: (_) {
                        if (!_busy) _updatePassword();
                      },
                    ),
                    const SizedBox(height: 20),
                    CyberButton(
                      label: t('Update password', 'Нова парола'),
                      busy: _busy,
                      icon: Icons.check,
                      onPressed: _updatePassword,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
