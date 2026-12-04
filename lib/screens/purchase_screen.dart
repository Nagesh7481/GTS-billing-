import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;

import '../core/app_state.dart';
import '../core/session.dart';
import '../core/store.dart';
import '../core/sync.dart';
import '../core/util.dart';
import '../theme.dart';

/// Purchase bills: a supplier name, amount, notes and photos / PDFs of the bill. Files are filed in Google Drive.
class PurchaseScreen extends StatefulWidget {
  const PurchaseScreen({super.key});

  @override
  State<PurchaseScreen> createState() => _PurchaseScreenState();
}

class _PurchaseScreenState extends State<PurchaseScreen> {
  List<Map<String, dynamic>> _rows = [];

  @override
  void initState() {
    super.initState();
    AppState.I.dataVersion.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    AppState.I.dataVersion.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final r = await Store.I.list('purchase');
    if (mounted) setState(() => _rows = r);
  }

  Future<void> _add() async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const _PurchaseForm()));
    if (ok == true) {
      AppState.I.changed();
    }
  }

  Future<void> _delete(Map<String, dynamic> r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete purchase bill?'),
        content: Text('${r['id']} - ${r['name']}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    await Store.I.remove('purchase', '${r['id']}');
    AppState.I.changed();
    AppState.I.sync();
  }

  @override
  Widget build(BuildContext context) {
    final canWrite = Session.can('purchase', 'write');
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: canWrite
          ? FloatingActionButton.extended(onPressed: _add, icon: const Icon(Icons.add_a_photo), label: const Text('Add purchase'))
          : null,
      body: _rows.isEmpty
          ? const Center(child: Text('No purchase bills yet.'))
          : ListView.builder(
              padding: const EdgeInsets.only(bottom: 90, top: 8),
              itemCount: _rows.length,
              itemBuilder: (_, i) {
                final r = _rows[i];
                final files = ((r['files'] ?? []) as List).map((e) => '$e').toList();
                return Card(
                  margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  child: ExpansionTile(
                    leading: CircleAvatar(
                      backgroundColor: kPurchaseColor.withOpacity(0.25),
                      child: const Icon(Icons.shopping_bag_outlined, color: Color(0xFF8D6E00)),
                    ),
                    title: Text('${r['id']}  -  ${r['name'] ?? ''}'),
                    subtitle: Text('${dmy('${r['date'] ?? ''}')}   ${toD(r['amount']) > 0 ? 'Rs ${money(toD(r['amount']))}' : ''}'),
                    children: [
                      if ('${r['notes'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.all(12), child: Text('${r['notes']}')),
                      for (final f in files)
                        ListTile(
                          dense: true,
                          leading: Icon(f.toLowerCase().endsWith('.pdf') ? Icons.picture_as_pdf : Icons.image_outlined),
                          title: Text(f, overflow: TextOverflow.ellipsis),
                          onTap: () async {
                            final path = p.join(Store.I.filesDir, f);
                            if (File(path).existsSync()) {
                              OpenFilex.open(path);
                            } else {
                              ScaffoldMessenger.of(context)
                                  .showSnackBar(const SnackBar(content: Text('File not on this phone yet - pull down to sync.')));
                            }
                          },
                        ),
                      if (canWrite)
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(onPressed: () => _delete(r), icon: const Icon(Icons.delete_outline), label: const Text('Delete')),
                        ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}

class _PurchaseForm extends StatefulWidget {
  const _PurchaseForm();

  @override
  State<_PurchaseForm> createState() => _PurchaseFormState();
}

class _PurchaseFormState extends State<_PurchaseForm> {
  final _name = TextEditingController();
  final _amount = TextEditingController();
  final _notes = TextEditingController();
  final List<String> _picked = []; // full paths of chosen files
  DateTime _date = DateTime.now();
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _camera() async {
    try {
      final x = await ImagePicker().pickImage(source: ImageSource.camera, imageQuality: 85);
      if (x != null) setState(() => _picked.add(x.path));
    } catch (e) {
      _msg('Camera not available: $e');
    }
  }

  Future<void> _gallery() async {
    try {
      final xs = await ImagePicker().pickMultiImage(imageQuality: 85);
      setState(() => _picked.addAll(xs.map((e) => e.path)));
    } catch (e) {
      _msg('Could not open gallery: $e');
    }
  }

  Future<void> _files() async {
    final r = await FilePicker.platform.pickFiles(allowMultiple: true, type: FileType.custom, allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png']);
    if (r == null) return;
    setState(() => _picked.addAll(r.files.where((f) => f.path != null).map((f) => f.path!)));
  }

  void _msg(String t) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) return _msg('Enter the supplier / bill name.');
    setState(() => _busy = true);
    try {
      final id = await Store.I.nextPurchaseId();
      await Directory(Store.I.filesDir).create(recursive: true);
      final names = <String>[];
      for (var i = 0; i < _picked.length; i++) {
        final ext = p.extension(_picked[i]).toLowerCase();
        final name = '${id}_${i + 1}${ext.isEmpty ? '.jpg' : ext}';
        await File(_picked[i]).copy(p.join(Store.I.filesDir, name));
        names.add(name);
      }
      final rec = <String, dynamic>{
        'id': id,
        'name': _name.text.trim(),
        'amount': toD(_amount.text),
        'notes': _notes.text.trim(),
        'date': isoDate(_date),
        'files': names,
        'created': DateTime.now().toIso8601String().split('.').first,
        'created_by': Session.creatorId,
      };
      await Store.I.save(rec, kind: 'purchase');
      AppState.I.changed();
      if (mounted) Navigator.of(context).pop(true);
      // File the photos in Drive in the background, then sync the record.
      () async {
        try {
          await SyncService.uploadPurchaseFiles(rec);
        } catch (_) {}
        AppState.I.sync();
      }();
    } catch (e) {
      _msg('$e');
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Add purchase bill')),
      body: ListView(padding: const EdgeInsets.all(14), children: [
        TextField(controller: _name, decoration: const InputDecoration(labelText: 'Supplier / bill name *')),
        const SizedBox(height: 10),
        TextField(
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Amount (optional)'),
        ),
        const SizedBox(height: 10),
        InkWell(
          onTap: () async {
            final d = await showDatePicker(context: context, initialDate: _date, firstDate: DateTime(2000), lastDate: DateTime(2100));
            if (d != null) setState(() => _date = d);
          },
          child: InputDecorator(
            decoration: const InputDecoration(labelText: 'Date', suffixIcon: Icon(Icons.calendar_today, size: 18)),
            child: Text(dmy(isoDate(_date))),
          ),
        ),
        const SizedBox(height: 10),
        TextField(controller: _notes, maxLines: 3, decoration: const InputDecoration(labelText: 'Notes')),
        const SizedBox(height: 14),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton.icon(onPressed: _camera, icon: const Icon(Icons.photo_camera), label: const Text('Camera')),
          OutlinedButton.icon(onPressed: _gallery, icon: const Icon(Icons.photo_library), label: const Text('Gallery')),
          OutlinedButton.icon(onPressed: _files, icon: const Icon(Icons.attach_file), label: const Text('PDF / file')),
        ]),
        for (var i = 0; i < _picked.length; i++)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.insert_drive_file_outlined),
            title: Text(p.basename(_picked[i]), overflow: TextOverflow.ellipsis),
            trailing: IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => _picked.removeAt(i))),
          ),
        const SizedBox(height: 20),
        FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Saving...' : 'Save')),
      ]),
    );
  }
}
