import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/drive_api.dart';
import '../core/session.dart';
import '../core/store.dart';
import 'home_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _uid = TextEditingController();
  final _pw = TextEditingController();
  bool _busy = false;
  bool _hide = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  /// Connect to the store's Google Drive with the built-in sign-in, and start loading the HSN list.
  Future<void> _prepare() async {
    await DriveApi.I.seedFromBundle();
    Store.I.seedHsn(); // background; the bill form can use it as soon as it is ready
    if (await DriveApi.I.isConnected()) {
      AppState.I.sync(); // pulls bills + the staff login list before the person even signs in
    }
  }

  Future<void> _login() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final err = await Session.login(_uid.text.trim(), _pw.text);
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _busy = false;
        _error = err;
      });
      return;
    }
    setState(() => _busy = false);
    Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const HomeScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 76,
                    height: 76,
                    decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(22)),
                    child: const Icon(Icons.receipt_long, color: Colors.white, size: 40),
                  ),
                  const SizedBox(height: 16),
                  const Text('GTS Billing', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
                  const Text('Gangu Tech Solutions', style: TextStyle(color: Colors.grey)),
                  const SizedBox(height: 28),
                  TextField(
                    controller: _uid,
                    autocorrect: false,
                    decoration: const InputDecoration(labelText: 'User ID', prefixIcon: Icon(Icons.person_outline)),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _pw,
                    obscureText: _hide,
                    onSubmitted: (_) => _login(),
                    decoration: InputDecoration(
                      labelText: 'Password',
                      prefixIcon: const Icon(Icons.lock_outline),
                      suffixIcon: IconButton(
                        icon: Icon(_hide ? Icons.visibility_off : Icons.visibility),
                        onPressed: () => setState(() => _hide = !_hide),
                      ),
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!, style: const TextStyle(color: Colors.red), textAlign: TextAlign.center),
                  ],
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: _busy ? null : _login,
                      child: _busy
                          ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Text('Sign in'),
                    ),
                  ),
                  const SizedBox(height: 16),
                  ValueListenableBuilder<String>(
                    valueListenable: AppState.I.syncText,
                    builder: (_, t, __) => Text(t, style: const TextStyle(color: Colors.grey, fontSize: 12), textAlign: TextAlign.center),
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
