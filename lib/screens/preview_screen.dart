import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../core/drive_api.dart';
import '../core/sync.dart';
import '../services/pdf_service.dart';

/// Shows the bill as a PDF. When [uploadAfter] is set (right after a final save) the PDF is also
/// filed in the dated Google Drive folder.
class PreviewScreen extends StatefulWidget {
  final Map<String, dynamic> rec;
  final bool uploadAfter;
  const PreviewScreen({super.key, required this.rec, this.uploadAfter = false});

  @override
  State<PreviewScreen> createState() => _PreviewScreenState();
}

class _PreviewScreenState extends State<PreviewScreen> {
  Uint8List? _pdf;
  String? _error;
  String _note = '';

  @override
  void initState() {
    super.initState();
    _build();
  }

  Future<void> _build() async {
    try {
      final bytes = await buildBillPdf(widget.rec);
      if (!mounted) return;
      setState(() => _pdf = bytes);
      if (widget.uploadAfter) _upload(bytes);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _upload(Uint8List bytes) async {
    try {
      if (!await DriveApi.I.isConnected()) {
        setState(() => _note = 'Not connected to Google Drive - PDF not filed');
        return;
      }
      setState(() => _note = 'Filing PDF in Google Drive...');
      await SyncService.uploadBillPdf(widget.rec, bytes);
      if (mounted) setState(() => _note = 'PDF filed in Google Drive');
    } catch (e) {
      if (mounted) setState(() => _note = 'Could not file PDF: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = '${widget.rec['id']}'.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.rec['id']}'),
        actions: [
          if (_pdf != null) ...[
            IconButton(
              tooltip: 'Share',
              icon: const Icon(Icons.share),
              onPressed: () => Printing.sharePdf(bytes: _pdf!, filename: '$name.pdf'),
            ),
            IconButton(
              tooltip: 'Print',
              icon: const Icon(Icons.print),
              onPressed: () => Printing.layoutPdf(onLayout: (_) async => _pdf!, name: name),
            ),
          ],
        ],
      ),
      body: _error != null
          ? Center(child: Padding(padding: const EdgeInsets.all(20), child: Text('Could not build the PDF:\n$_error')))
          : _pdf == null
              ? const Center(child: CircularProgressIndicator())
              : Column(children: [
                  if (_note.isNotEmpty)
                    Container(
                      width: double.infinity,
                      color: Theme.of(context).colorScheme.primaryContainer,
                      padding: const EdgeInsets.all(8),
                      child: Text(_note, style: const TextStyle(fontSize: 12)),
                    ),
                  Expanded(
                    child: PdfPreview(
                      build: (_) async => _pdf!,
                      canChangeOrientation: false,
                      canChangePageFormat: false,
                      canDebug: false,
                      useActions: false,
                    ),
                  ),
                ]),
    );
  }
}
