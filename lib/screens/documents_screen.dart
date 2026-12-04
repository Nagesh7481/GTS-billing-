import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/drive_api.dart';
import '../core/session.dart';

/// The Documents vault: GTS/Documents/<category>/<files> in Google Drive.
class DocumentsScreen extends StatefulWidget {
  const DocumentsScreen({super.key});

  @override
  State<DocumentsScreen> createState() => _DocumentsScreenState();
}

class _DocumentsScreenState extends State<DocumentsScreen> {
  String? _rootId; // GTS/Documents folder id
  String? _catId;
  String _catName = '';
  List<Map<String, dynamic>> _items = [];
  bool _busy = true;
  String _error = '';

  bool get _canWrite => Session.can('documents', 'write');

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      if (!await DriveApi.I.isConnected()) {
        setState(() {
          _error = 'Not connected to Google Drive.';
          _busy = false;
        });
        return;
      }
      _rootId = await DriveApi.I.ensurePath([DriveApi.rootName, 'Documents']);
      await _reload();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reload() async {
    final parent = _catId ?? _rootId!;
    final list = await DriveApi.I.listChildren(parent);
    list.sort((a, b) {
      final fa = a['mimeType'] == 'application/vnd.google-apps.folder' ? 0 : 1;
      final fb = b['mimeType'] == 'application/vnd.google-apps.folder' ? 0 : 1;
      if (fa != fb) return fa - fb;
      return '${a['name']}'.toLowerCase().compareTo('${b['name']}'.toLowerCase());
    });
    if (mounted) setState(() => _items = list);
  }

  void _msg(String t) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  Future<void> _newCategory() async {
    final c = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New category'),
        content: TextField(controller: c, autofocus: true, decoration: const InputDecoration(hintText: 'e.g. GST Returns')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Create')),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    setState(() => _busy = true);
    try {
      await DriveApi.I.ensurePath([DriveApi.rootName, 'Documents', name]);
      await _reload();
    } catch (e) {
      _msg('$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _upload() async {
    final r = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (r == null || _catId == null) return;
    setState(() => _busy = true);
    try {
      for (final f in r.files) {
        if (f.path == null) continue;
        final bytes = await File(f.path!).readAsBytes();
        await DriveApi.I.putFile(f.name, _catId!, bytes, 'application/octet-stream');
      }
      await _reload();
      _msg('Uploaded');
    } catch (e) {
      _msg('Upload failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openFile(Map<String, dynamic> f) async {
    setState(() => _busy = true);
    try {
      final bytes = await DriveApi.I.download('${f['id']}');
      final dir = await getTemporaryDirectory();
      final path = p.join(dir.path, '${f['name']}');
      await File(path).writeAsBytes(bytes);
      await OpenFilex.open(path);
    } catch (e) {
      _msg('Could not open: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _trash(Map<String, dynamic> f) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Move to Drive bin?'),
        content: Text('${f['name']}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await DriveApi.I.trash('${f['id']}');
      await _reload();
    } catch (e) {
      _msg('$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error.isNotEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(_error, textAlign: TextAlign.center),
            const SizedBox(height: 10),
            OutlinedButton(onPressed: _init, child: const Text('Try again')),
          ]),
        ),
      );
    }
    final inFolder = _catId != null;
    return PopScope(
      canPop: !inFolder,
      onPopInvoked: (didPop) async {
        if (!didPop && inFolder) {
          _catId = null;
          _catName = '';
          setState(() => _busy = true);
          await _reload();
          if (mounted) setState(() => _busy = false);
        }
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        floatingActionButton: !_canWrite || _busy
            ? null
            : FloatingActionButton.extended(
                onPressed: inFolder ? _upload : _newCategory,
                icon: Icon(inFolder ? Icons.upload_file : Icons.create_new_folder_outlined),
                label: Text(inFolder ? 'Upload' : 'New category'),
              ),
        body: Column(children: [
          if (_busy) const LinearProgressIndicator(),
          if (inFolder)
            ListTile(
              leading: const Icon(Icons.arrow_back),
              title: Text(_catName, style: const TextStyle(fontWeight: FontWeight.w600)),
              onTap: () async {
                _catId = null;
                _catName = '';
                setState(() => _busy = true);
                await _reload();
                if (mounted) setState(() => _busy = false);
              },
            ),
          Expanded(
            child: _items.isEmpty && !_busy
                ? Center(child: Text(inFolder ? 'No files here yet.' : 'No categories yet.'))
                : RefreshIndicator(
                    onRefresh: _reload,
                    child: ListView.builder(
                      padding: const EdgeInsets.only(bottom: 90),
                      itemCount: _items.length,
                      itemBuilder: (_, i) {
                        final f = _items[i];
                        final isFolder = f['mimeType'] == 'application/vnd.google-apps.folder';
                        return ListTile(
                          leading: Icon(isFolder ? Icons.folder : Icons.insert_drive_file_outlined),
                          title: Text('${f['name']}'),
                          trailing: !isFolder && _canWrite
                              ? IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => _trash(f))
                              : null,
                          onTap: () async {
                            if (isFolder) {
                              _catId = '${f['id']}';
                              _catName = '${f['name']}';
                              setState(() => _busy = true);
                              await _reload();
                              if (mounted) setState(() => _busy = false);
                            } else {
                              _openFile(f);
                            }
                          },
                        );
                      },
                    ),
                  ),
          ),
        ]),
      ),
    );
  }
}
