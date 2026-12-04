import 'dart:convert';

import 'package:flutter/material.dart';

import '../core/session.dart';
import '../core/users.dart';
import '../core/util.dart';

/// Manage staff logins (same as the desktop app). Changes are shared with the PC through Google Drive.
class UsersScreen extends StatefulWidget {
  const UsersScreen({super.key});

  @override
  State<UsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends State<UsersScreen> {
  Map<String, dynamic> _idx = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final i = await UsersIndex.load();
    if (mounted) setState(() {
      _idx = i;
      _loading = false;
    });
  }

  List<Map<String, dynamic>> get _users => (_idx['users'] as List).cast<Map<String, dynamic>>();

  Future<void> _edit([Map<String, dynamic>? u]) async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => _UserForm(user: u)));
    if (saved == true) _load();
  }

  Future<void> _delete(Map<String, dynamic> u) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete user?'),
        content: Text('${u['Name']} (${u['UserID']}) will no longer be able to sign in. Their bills are not deleted.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    final idx = await UsersIndex.load();
    (idx['users'] as List).removeWhere((x) => x['UserID'] == u['UserID']);
    final err = await UsersIndex.save(idx);
    if (err != null && mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final users = _users;
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(),
        icon: const Icon(Icons.person_add_alt),
        label: const Text('Add user'),
      ),
      body: users.isEmpty
          ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('No staff users yet. Tap "Add user" to create one.')))
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
              itemCount: users.length,
              itemBuilder: (_, i) {
                final u = users[i];
                return Card(
                  child: ListTile(
                    onTap: () => _edit(u),
                    leading: const CircleAvatar(child: Icon(Icons.person)),
                    title: Text('${u['Name'] ?? ''}'.isEmpty ? '${u['UserID']}' : '${u['Name']}'),
                    subtitle: Text('ID: ${u['UserID']}  -  ${u['AccessLevel'] == 'full' ? 'Full access' : 'Custom access'}'),
                    trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => _delete(u)),
                  ),
                );
              },
            ),
    );
  }
}

class _UserForm extends StatefulWidget {
  final Map<String, dynamic>? user;
  const _UserForm({this.user});

  @override
  State<_UserForm> createState() => _UserFormState();
}

class _UserFormState extends State<_UserForm> {
  final _id = TextEditingController();
  final _pw = TextEditingController();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _addr = TextEditingController();
  String _level = 'custom';
  final Map<String, String> _acc = {};
  bool _showPw = false;
  bool _busy = false;

  bool get _isNew => widget.user == null;

  @override
  void initState() {
    super.initState();
    final u = widget.user;
    if (u != null) {
      _id.text = '${u['UserID']}';
      _pw.text = '${u['Password'] ?? ''}';
      _name.text = '${u['Name'] ?? ''}';
      _email.text = '${u['Email'] ?? ''}';
      _phone.text = '${u['Phone'] ?? ''}';
      _addr.text = '${u['Address'] ?? ''}';
      _level = '${u['AccessLevel']}' == 'full' ? 'full' : 'custom';
      try {
        final raw = jsonDecode('${u['AccessJSON'] ?? '{}'}') as Map;
        raw.forEach((k, v) => _acc['$k'] = '$v');
      } catch (_) {}
    } else {
      for (final f in Session.allFeatures) {
        _acc[f[0]] = (f[0] == 'invoice' || f[0] == 'quotation') ? 'read' : 'none';
      }
    }
  }

  @override
  void dispose() {
    for (final c in [_id, _pw, _name, _email, _phone, _addr]) {
      c.dispose();
    }
    super.dispose();
  }

  void _msg(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _save() async {
    final uid = _id.text.trim();
    if (uid.isEmpty) return _msg('Enter a user ID.');
    if (_pw.text.isEmpty) return _msg('Enter a password.');
    setState(() => _busy = true);
    final idx = await UsersIndex.load();
    final users = (idx['users'] as List).cast<Map<String, dynamic>>();
    final adminId = '${(idx['admin'] as Map)['UserID']}';
    final clash = users.any((x) => '${x['UserID']}' == uid && (_isNew || uid != '${widget.user!['UserID']}'));
    if (clash || uid == adminId) {
      setState(() => _busy = false);
      return _msg('That user ID is already used.');
    }
    final rec = <String, dynamic>{
      ...?widget.user,
      'UserID': uid,
      'Password': _pw.text,
      'Name': _name.text.trim(),
      'Email': _email.text.trim(),
      'Phone': _phone.text.trim(),
      'Address': _addr.text.trim(),
      'AccessLevel': _level,
      'AccessJSON': jsonEncode(_acc),
      'CreatedOn': '${widget.user?['CreatedOn'] ?? ''}'.isEmpty ? dmy(isoDate(DateTime.now())) : widget.user!['CreatedOn'],
    };
    users.removeWhere((x) => '${x['UserID']}' == (widget.user == null ? uid : '${widget.user!['UserID']}'));
    users.add(rec);
    idx['users'] = users;
    final err = await UsersIndex.save(idx);
    if (!mounted) return;
    if (err != null) _msg(err);
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_isNew ? 'Add user' : 'Edit user')),
      body: ListView(padding: const EdgeInsets.all(14), children: [
        TextField(controller: _name, decoration: const InputDecoration(labelText: 'Name')),
        const SizedBox(height: 10),
        TextField(controller: _id, decoration: const InputDecoration(labelText: 'User ID *')),
        const SizedBox(height: 10),
        TextField(
          controller: _pw,
          obscureText: !_showPw,
          decoration: InputDecoration(
            labelText: 'Password *',
            suffixIcon: IconButton(icon: Icon(_showPw ? Icons.visibility_off : Icons.visibility), onPressed: () => setState(() => _showPw = !_showPw)),
          ),
        ),
        const SizedBox(height: 10),
        TextField(controller: _email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email')),
        const SizedBox(height: 10),
        TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Phone')),
        const SizedBox(height: 10),
        TextField(controller: _addr, maxLines: 2, decoration: const InputDecoration(labelText: 'Address')),
        const SizedBox(height: 16),
        const Text('Access', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'full', label: Text('Full access')),
            ButtonSegment(value: 'custom', label: Text('Custom')),
          ],
          selected: {_level},
          onSelectionChanged: (s) => setState(() => _level = s.first),
        ),
        if (_level == 'custom')
          for (final f in Session.allFeatures)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(children: [
                Expanded(child: Text(f[1])),
                SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: 'none', label: Text('None')),
                    ButtonSegment(value: 'read', label: Text('View')),
                    ButtonSegment(value: 'write', label: Text('Edit')),
                  ],
                  selected: {_acc[f[0]] ?? 'none'},
                  onSelectionChanged: (s) => setState(() => _acc[f[0]] = s.first),
                ),
              ]),
            ),
        const SizedBox(height: 8),
        const Text('Bills a user creates are visible only to that user and to you. Customise, Developer Options and Manage Users exist only on the PC.',
            style: TextStyle(fontSize: 11, color: Colors.grey)),
        const SizedBox(height: 16),
        FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Saving...' : 'Save user')),
        const SizedBox(height: 30),
      ]),
    );
  }
}
