import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/app_state.dart';
import '../core/drive_api.dart';
import '../core/record.dart';
import '../core/session.dart';
import '../core/store.dart';
import '../theme.dart';
import '../widgets/connect_drive.dart';

const _headerLabels = {
  'business_name': 'Business name',
  'address': 'Address',
  'phone': 'Phone',
  'email': 'Email',
  'gstin': 'GSTIN',
  'pan': 'PAN',
  'state': 'State',
  'state_code': 'State code',
  'bank_holder': 'Account holder',
  'bank_name': 'Bank name',
  'bank_branch': 'Branch',
  'bank_acno': 'Account number',
  'bank_ifsc': 'IFSC',
  'signatory': 'Authorised signatory',
};

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final Map<String, TextEditingController> _h = {};
  Map<String, dynamic> _profile = {'include_logo': true, 'include_signature': true, 'include_stamp': true};
  bool _loaded = false;
  bool _connected = false;
  String _email = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in _h.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final hdr = await loadHeader();
    for (final k in _headerLabels.keys) {
      _h[k] = TextEditingController(text: hdr[k] ?? '');
    }
    final pr = await Store.I.getJson('profile');
    _profile = {
      'include_logo': pr['include_logo'] ?? true,
      'include_signature': pr['include_signature'] ?? true,
      'include_stamp': pr['include_stamp'] ?? true,
    };
    _connected = await DriveApi.I.isConnected();
    _email = await DriveApi.I.email();
    if (mounted) setState(() => _loaded = true);
  }

  void _msg(String t) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  Future<void> _saveHeader() async {
    await saveHeader({for (final e in _h.entries) e.key: e.value.text.trim()});
    _msg('Business details saved on this phone');
  }

  Future<void> _saveProfile() => Store.I.setJson('profile', _profile);

  Future<void> _pickImage(String key, String label) async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (x == null) return;
    final dir = await getApplicationDocumentsDirectory();
    final dest = p.join(dir.path, '${key}_${DateTime.now().millisecondsSinceEpoch}${p.extension(x.path)}');
    await File(x.path).copy(dest);
    await Store.I.set(key, dest);
    _msg('$label updated');
    setState(() {});
  }

  Future<void> _connect() async {
    final ok = await connectDrive(context);
    if (ok) {
      _connected = true;
      _email = await DriveApi.I.email();
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const Center(child: CircularProgressIndicator());
    final app = AppState.I;
    return ListView(padding: const EdgeInsets.all(14), children: [
      _title('Google Drive'),
      Card(
        child: Column(children: [
          ListTile(
            leading: Icon(_connected ? Icons.cloud_done_outlined : Icons.cloud_off_outlined),
            title: Text(_connected ? 'Connected' : 'Not connected'),
            subtitle: Text(_connected ? (_email.isEmpty ? 'Store Google account' : _email) : 'Use "Connect" to sign in with the store account'),
          ),
          ValueListenableBuilder<String>(
            valueListenable: app.syncText,
            builder: (_, t, __) => Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: Text(t, style: const TextStyle(fontSize: 12))),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Row(children: [
              if (!_connected) Expanded(child: FilledButton(onPressed: _connect, child: const Text('Connect'))),
              if (_connected) Expanded(child: FilledButton(onPressed: () => app.sync(), child: const Text('Sync now'))),
            ]),
          ),
        ]),
      ),
      _title('Appearance'),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 10, runSpacing: 10, children: [
              for (final c in kSwatches)
                GestureDetector(
                  onTap: () async {
                    await app.saveTheme(color: c);
                    setState(() {});
                  },
                  child: CircleAvatar(
                    backgroundColor: c,
                    radius: 18,
                    child: app.accent.value.value == c.value ? const Icon(Icons.check, color: Colors.white, size: 18) : null,
                  ),
                ),
            ]),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Dark mode'),
              value: app.dark.value,
              onChanged: (v) async {
                await app.saveTheme(isDark: v);
                setState(() {});
              },
            ),
          ]),
        ),
      ),
      _title('Print on bills'),
      Card(
        child: Column(children: [
          for (final e in const [
            ['include_logo', 'Logo', 'logo_path'],
            ['include_signature', 'Signature', 'sig_path'],
            ['include_stamp', 'Stamp', 'stamp_path'],
          ])
            ListTile(
              title: Text(e[1]),
              subtitle: const Text('Tap the picture icon to choose an image'),
              leading: Switch(
                value: _profile[e[0]] == true,
                onChanged: (v) async {
                  setState(() => _profile[e[0]] = v);
                  await _saveProfile();
                },
              ),
              trailing: IconButton(icon: const Icon(Icons.image_outlined), onPressed: () => _pickImage(e[2], e[1])),
            ),
        ]),
      ),
      _title('Business & bank details'),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(children: [
            for (final e in _headerLabels.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: TextField(
                  controller: _h[e.key],
                  maxLines: e.key == 'address' ? 3 : 1,
                  minLines: 1,
                  decoration: InputDecoration(labelText: e.value),
                ),
              ),
            SizedBox(width: double.infinity, child: FilledButton(onPressed: _saveHeader, child: const Text('Save'))),
            const SizedBox(height: 6),
            const Text('These are kept on this phone and printed on the bills made here.', style: TextStyle(fontSize: 11, color: Colors.grey)),
          ]),
        ),
      ),
      if (Session.isAdmin) const SizedBox(height: 4),
      const SizedBox(height: 40),
    ]);
  }

  Widget _title(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
        child: Text(t, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
      );
}
