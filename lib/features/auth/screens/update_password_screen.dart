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
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: color),
    );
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
    const bg = Color(0xFF050510);
    const cyan = Color(0xFF00F3FF);

    return Stack(
      children: [
        Scaffold(
          backgroundColor: bg,
          appBar: AppBar(title: const Text('Update Password')),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_accountEmail.isNotEmpty) ...[
                      Text(
                        'Account: $_accountEmail',
                        style: const TextStyle(
                          color: cyan,
                          fontFamily: 'monospace',
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    TextField(
                      controller: _password,
                      obscureText: !_showPassword,
                      autocorrect: false,
                      enableSuggestions: false,
                      style:
                          const TextStyle(color: cyan, fontFamily: 'monospace'),
                      decoration: InputDecoration(
                        labelText: 'New Password',
                        suffixIcon: IconButton(
                          tooltip: _showPassword ? 'Hide password' : 'Show password',
                          icon: Icon(
                            _showPassword ? Icons.visibility_off : Icons.visibility,
                          ),
                          onPressed: () =>
                              setState(() => _showPassword = !_showPassword),
                        ),
                      ),
                      textInputAction: TextInputAction.next,
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _confirm,
                      obscureText: !_showPassword,
                      autocorrect: false,
                      enableSuggestions: false,
                      style:
                          const TextStyle(color: cyan, fontFamily: 'monospace'),
                      decoration:
                          const InputDecoration(labelText: 'Confirm Password'),
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _busy ? null : _updatePassword(),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      height: 48,
                      child: OutlinedButton(
                        onPressed: _busy ? null : _updatePassword,
                        child: _busy
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Text('UPDATE PASSWORD'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (_busy) ...[
          const ModalBarrier(dismissible: false, color: Color(0x99000000)),
          const Center(child: CircularProgressIndicator()),
        ],
      ],
    );
  }
}

