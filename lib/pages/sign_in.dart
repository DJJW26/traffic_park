import 'package:flutter/material.dart';

import '../client.dart';
import 'park_page.dart';

class SignInPage extends StatefulWidget {
  const SignInPage({super.key, required this.client});

  final ParkClient client;

  @override
  State<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<SignInPage> {
  final _form = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _register = false;
  bool _visible = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  void _toggleMode() {
    _form.currentState?.reset();
    _password.clear();
    setState(() {
      _register = !_register;
      _visible = false;
      _error = null;
    });
  }

  Future<void> _submit() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() => _error = null);
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _visible = false;
    });
    try {
      await widget.client.signIn(
        _username.text.trim(),
        _password.text,
        register: _register,
      );
    } on ApiError catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ParkPage(
      children: [
        PageHeading(_register ? 'Create an account' : 'Welcome back'),
        const SizedBox(height: 12),
        const Text(
          'Connect to the lot’s Wi-Fi. Your account and reservations stay on the local server.',
        ),
        TextButton.icon(
          icon: const Icon(Icons.local_parking_outlined),
          onPressed: _busy ? null : () => Navigator.pushNamed(context, '/home'),
          label: const Text('Explore demo'),
        ),
        const SizedBox(height: 12),
        Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                key: const Key('username'),
                controller: _username,
                enabled: !_busy,
                autocorrect: false,
                enableSuggestions: false,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Username',
                  border: OutlineInputBorder(),
                  errorMaxLines: 4,
                ),
                validator: (value) {
                  if (!RegExp(
                    r'^[a-zA-Z0-9_.-]{3,32}$',
                  ).hasMatch(value!.trim())) {
                    return 'Use 3–32 letters (A–Z), numbers, periods, dashes or underscores.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),
              TextFormField(
                key: const Key('password'),
                controller: _password,
                enabled: !_busy,
                obscureText: !_visible,
                autocorrect: false,
                enableSuggestions: false,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  labelText: 'Password',
                  border: const OutlineInputBorder(),
                  errorMaxLines: 3,
                  suffixIcon: IconButton(
                    key: const Key('show-password'),
                    tooltip: _visible ? 'Hide password' : 'Show password',
                    onPressed: _busy
                        ? null
                        : () => setState(() => _visible = !_visible),
                    icon: Icon(
                      _visible ? Icons.visibility_off : Icons.visibility,
                    ),
                  ),
                ),
                validator: (value) {
                  final length = value!.runes.length;
                  return length >= 8 && length <= 128
                      ? null
                      : 'Use 8–128 characters.';
                },
              ),
              if (_error != null) ...[
                const SizedBox(height: 16),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _error!,
                    key: const Key('auth-error'),
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              ],
              const SizedBox(height: 20),
              FilledButton(
                key: const Key('auth-submit'),
                style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
                onPressed: _busy ? null : _submit,
                child: _busy
                    ? const SizedBox.square(
                        dimension: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          semanticsLabel: 'Connecting',
                        ),
                      )
                    : Text(_register ? 'Create account' : 'Sign in'),
              ),
              const SizedBox(height: 8),
              TextButton(
                key: const Key('auth-toggle'),
                onPressed: _busy ? null : _toggleMode,
                child: Text(
                  _register
                      ? 'Already registered? Sign in'
                      : 'Create an account',
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        ),
        if (!_register) ...[
          const Divider(height: 32),
          const Text(
            'Forgot your password? Ask the parking attendant to reset it.',
          ),
        ],
      ],
    );
  }
}
