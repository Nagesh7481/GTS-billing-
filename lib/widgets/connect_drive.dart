import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/app_state.dart';
import '../core/drive_api.dart';

String _extractCode(String text) {
  final t = text.trim();
  final i = t.indexOf('code=');
  if (i < 0) return t;
  var c = t.substring(i + 5);
  final e = c.indexOf('&');
  if (e >= 0) c = c.substring(0, e);
  return Uri.decodeComponent(c);
}

/// Signs in to the store's Google account in the phone's browser (once), then syncs.
/// If the browser page never finishes loading, the person can paste the browser's address here instead.
/// Returns true when connected.
Future<bool> connectDrive(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  AuthSession? s;
  try {
    s = await DriveApi.I.beginAuth();
    var ok = false;
    for (final mode in [LaunchMode.externalApplication, LaunchMode.platformDefault]) {
      try {
        ok = await launchUrl(s.url, mode: mode);
      } catch (_) {
        ok = false;
      }
      if (ok) break;
    }
    if (!ok) throw DriveException('Could not open the browser.');
    if (!context.mounted) return false;
    final code = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _CodeDialog(session: s!),
    );
    if (code == null || code.isEmpty) return false;
    final email = await DriveApi.I.finishAuth(s, code);
    messenger.showSnackBar(SnackBar(content: Text('Connected to Google Drive ($email)')));
    AppState.I.sync();
    return true;
  } catch (e) {
    if (context.mounted) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Could not connect'),
          content: Text('$e'.replaceAll('Exception: ', '')),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
        ),
      );
    }
    return false;
  } finally {
    await s?.close();
  }
}

class _CodeDialog extends StatefulWidget {
  final AuthSession session;
  const _CodeDialog({required this.session});

  @override
  State<_CodeDialog> createState() => _CodeDialogState();
}

class _CodeDialogState extends State<_CodeDialog> {
  final _ctl = TextEditingController();
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    widget.session.serverCode.then((c) {
      if (mounted && !_closed) {
        _closed = true;
        Navigator.of(context).pop(c);
      }
    });
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _done(String? v) {
    if (_closed) return;
    _closed = true;
    Navigator.of(context).pop(v);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Finish Google sign-in'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('1. In the browser choose the store account and tap Allow.\n'
              '2. This screen closes by itself when it works.\n\n'
              'If the browser page keeps loading, stop it, tap the address bar, copy the whole address '
              '(it starts with http://127.0.0.1) and paste it below.'),
          const SizedBox(height: 12),
          TextField(
            controller: _ctl,
            maxLines: 3,
            decoration: const InputDecoration(hintText: 'Paste the address here'),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => _done(null), child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            final c = _extractCode(_ctl.text);
            if (c.isEmpty) return;
            _done(c);
          },
          child: const Text('Connect'),
        ),
      ],
    );
  }
}
