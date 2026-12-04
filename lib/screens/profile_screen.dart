import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/drive_api.dart';
import '../core/record.dart';
import '../core/session.dart';
import '../core/store.dart';
import '../core/users.dart';
import '../widgets/connect_drive.dart';
import 'login_screen.dart';

/// Who is signed in, what they may open, the business details and the Google Drive link.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  Map<String, String> _hdr = {};
  Map<String, dynamic> _idx = {};
  final Map<String, TextEditingController> _pf = {};
  final _admId = TextEditingController();
  final _admPw = TextEditingController();
  Set<String> _hidden = {};
  bool _connected = false;
  String _email = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final h = await loadHeader();
    final idx = await UsersIndex.load();
    final prof = idx['profile'] as Map;
    for (final k in ['app_name', 'user_name', 'phone', 'email']) {
      _pf.putIfAbsent(k, () => TextEditingController()).text = '${prof[k] ?? ''}';
    }
    _admId.text = '${(idx['admin'] as Map)['UserID']}';
    _admPw.text = '${(idx['admin'] as Map)['Password']}';
    _idx = idx;
    _hidden = (await Store.I.get('hidden_nav')).split(',').where((e) => e.isNotEmpty).toSet();
    final c = await DriveApi.I.isConnected();
    final e = await DriveApi.I.email();
    if (mounted) setState(() {
      _hdr = h;
      _connected = c;
      _email = e;
    });
  }

  void _msg(String t) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  Future<void> _saveProfile() async {
    final idx = await UsersIndex.load();
    final prof = idx['profile'] as Map;
    for (final e in _pf.entries) {
      prof[e.key] = e.value.text.trim();
    }
    final err = await UsersIndex.save(idx);
    _msg(err ?? 'Profile saved (shared with the PC)');
  }

  Future<void> _saveCreds() async {
    if (_admId.text.trim().isEmpty || _admPw.text.isEmpty) return _msg('User ID and password cannot be empty.');
    final idx = await UsersIndex.load();
    final clash = (idx['users'] as List).any((u) => '${u['UserID']}' == _admId.text.trim());
    if (clash) return _msg('A staff user already has that ID.');
    idx['admin'] = {'UserID': _admId.text.trim(), 'Password': _admPw.text};
    final err = await UsersIndex.save(idx);
    _msg(err ?? 'Owner login changed (the PC gets it on its next sync)');
  }

  Future<void> _toggleNav(String key, bool show) async {
    setState(() => show ? _hidden.remove(key) : _hidden.add(key));
    await Store.I.set('hidden_nav', _hidden.join(','));
  }

  Widget _editCard(String title, List<Widget> kids) => Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            ...kids,
          ]),
        ),
      );

  String _levelText(String f) {
    if (Session.isAdmin || Session.current?.level == 'full') return 'Full access';
    switch (Session.current?.access[f] ?? 'none') {
      case 'write':
        return 'View & edit';
      case 'read':
        return 'View only';
      default:
        return 'No access';
    }
  }

  Widget _row(String l, String v) => v.trim().isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 110, child: Text(l, style: const TextStyle(color: Colors.grey, fontSize: 12))),
            Expanded(child: Text(v)),
          ]),
        );

  @override
  Widget build(BuildContext context) {
    final u = Session.current;
    return Scaffold(
      appBar: AppBar(title: const Text('My profile')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Center(
          child: CircleAvatar(
            radius: 36,
            backgroundColor: Theme.of(context).colorScheme.primary,
            child: const Icon(Icons.person, color: Colors.white, size: 40),
          ),
        ),
        const SizedBox(height: 10),
        Center(child: Text(Session.displayName, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
        Center(child: Text(Session.isAdmin ? 'Owner (super user)' : 'Staff user', style: const TextStyle(color: Colors.grey))),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Login', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              _row('User ID', Session.isAdmin ? 'Owner account' : (u?.id ?? '')),
              _row('Name', Session.isAdmin ? '' : (u?.name ?? '')),
              _row('Bills shown', Session.isAdmin ? 'All bills (with who created them)' : 'Only the bills you created'),
            ]),
          ),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('What you can use', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              for (final f in Session.allFeatures) _row(f[1], _levelText(f[0])),
            ]),
          ),
        ),
        if (Session.isAdmin) ...[
          _editCard('Profile information', [
            for (final e in const {'app_name': 'Application name', 'user_name': 'Name', 'phone': 'Phone number', 'email': 'E-mail'}.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: TextField(controller: _pf[e.key], decoration: InputDecoration(labelText: e.value)),
              ),
            FilledButton(onPressed: _saveProfile, child: const Text('Save profile')),
          ]),
          _editCard('Owner login (credentials)', [
            TextField(controller: _admId, decoration: const InputDecoration(labelText: 'User ID')),
            const SizedBox(height: 10),
            TextField(controller: _admPw, decoration: const InputDecoration(labelText: 'Password')),
            const SizedBox(height: 10),
            FilledButton(onPressed: _saveCreds, child: const Text('Save login')),
          ]),
        ],
        _editCard('Menu items (this phone)', [
          const Text('Untick an item to hide it from the menu. Nothing is deleted.', style: TextStyle(fontSize: 11, color: Colors.grey)),
          for (final n in const [
            ['invoice', 'Invoices'], ['quotation', 'Quotations'], ['draft', 'Drafts'], ['purchase', 'Purchase Bills'],
            ['eway', 'E-way Bill'], ['documents', 'Documents'],
          ])
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(n[1]),
              value: !_hidden.contains(n[0]),
              onChanged: (v) => _toggleNav(n[0], v == true),
            ),
        ]),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Business', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              _row('Name', _hdr['business_name'] ?? ''),
              _row('GSTIN', _hdr['gstin'] ?? ''),
              _row('PAN', _hdr['pan'] ?? ''),
              _row('Phone', _hdr['phone'] ?? ''),
              _row('Email', _hdr['email'] ?? ''),
              _row('Address', _hdr['address'] ?? ''),
            ]),
          ),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Google Drive', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              _row('Status', _connected ? 'Connected' : 'Not connected'),
              _row('Account', _email),
              ValueListenableBuilder<String>(
                valueListenable: AppState.I.syncText,
                builder: (_, t, __) => _row('Last sync', t),
              ),
              const SizedBox(height: 8),
              Row(children: [
                if (!_connected)
                  FilledButton(
                    onPressed: () async {
                      await connectDrive(context);
                      _load();
                    },
                    child: const Text('Connect Google Drive'),
                  ),
                if (_connected) FilledButton(onPressed: () => AppState.I.sync(), child: const Text('Sync now')),
              ]),
            ]),
          ),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () {
            Session.logout();
            Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const LoginScreen()), (_) => false);
          },
          icon: const Icon(Icons.logout),
          label: const Text('Sign out'),
        ),
      ]),
    );
  }
}
