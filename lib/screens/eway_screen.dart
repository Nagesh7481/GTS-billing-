import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/store.dart';

/// Opens the government E-way bill portal and keeps the login handy to copy.
class EwayScreen extends StatefulWidget {
  const EwayScreen({super.key});

  @override
  State<EwayScreen> createState() => _EwayScreenState();
}

class _EwayScreenState extends State<EwayScreen> {
  final _user = TextEditingController();
  final _pass = TextEditingController();
  bool _hide = true;

  @override
  void initState() {
    super.initState();
    () async {
      _user.text = await Store.I.get('eway_user');
      _pass.text = await Store.I.get('eway_pass');
      if (mounted) setState(() {});
    }();
  }

  @override
  void dispose() {
    _user.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _saveCreds() async {
    await Store.I.set('eway_user', _user.text.trim());
    await Store.I.set('eway_pass', _pass.text);
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Saved on this phone')));
  }

  Future<void> _copy(String t, String what) async {
    await Clipboard.setData(ClipboardData(text: t));
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$what copied')));
  }

  static const _url = 'https://ewaybillgst.gov.in/login.aspx';

  Future<void> _open() async {
    // copy the user name first so it can be pasted into the portal's login box
    if (_user.text.trim().isNotEmpty) {
      await Clipboard.setData(ClipboardData(text: _user.text.trim()));
    }
    final uri = Uri.parse(_url);
    var ok = false;
    for (final mode in [LaunchMode.externalApplication, LaunchMode.platformDefault, LaunchMode.inAppBrowserView]) {
      try {
        ok = await launchUrl(uri, mode: mode);
      } catch (_) {
        ok = false;
      }
      if (ok) break;
    }
    if (!mounted) return;
    if (ok) {
      if (_user.text.trim().isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('User name copied - paste it on the login page')));
      }
    } else {
      await Clipboard.setData(const ClipboardData(text: _url));
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No browser could be opened. The link was copied - paste it in your browser.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('E-way bill portal', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      const SizedBox(height: 6),
      const Text('Generate the e-way bill on the official site. Your login is kept only on this phone so you can copy it into the portal.'),
      const SizedBox(height: 14),
      FilledButton.icon(onPressed: _open, icon: const Icon(Icons.open_in_new), label: const Text('Open e-way bill login')),
      const SizedBox(height: 20),
      TextField(
        controller: _user,
        decoration: InputDecoration(labelText: 'User name', suffixIcon: IconButton(icon: const Icon(Icons.copy), onPressed: () => _copy(_user.text, 'User name'))),
      ),
      const SizedBox(height: 10),
      TextField(
        controller: _pass,
        obscureText: _hide,
        decoration: InputDecoration(
          labelText: 'Password',
          suffixIcon: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(icon: Icon(_hide ? Icons.visibility : Icons.visibility_off), onPressed: () => setState(() => _hide = !_hide)),
            IconButton(icon: const Icon(Icons.copy), onPressed: () => _copy(_pass.text, 'Password')),
          ]),
        ),
      ),
      const SizedBox(height: 12),
      OutlinedButton(onPressed: _saveCreds, child: const Text('Save login on this phone')),
    ]);
  }
}
