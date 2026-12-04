import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/record.dart';
import '../core/store.dart';
import '../core/util.dart';

const String _nbsp = ' ';
const Map<String, int> _blankWidth = {
  'address': 56, 'city': 24, 'state': 22, 'code': 4, 'gstin': 26, 'pan': 18, 'pin code': 14, 'mob no': 20,
  'e-mail': 34, 'date': 18, 'e-way bill no': 26, 'challan no': 20, 'order no': 20, 'terms of payment': 26,
  'transporter': 28, 'l.r. no': 18, 'destination': 26, 'vehicle no': 18, 'terms of delivery': 26,
};

/// A printed value, or blank spaces sized for that kind of field when nothing was entered.
String _shown(String label, String value) =>
    value.trim().isNotEmpty ? value : _nbsp * (_blankWidth[label.trim().toLowerCase()] ?? 16);

Future<Uint8List?> _imageBytes(String key) async {
  try {
    final path = await Store.I.get(key);
    if (path.isEmpty || !File(path).existsSync()) return null;
    return await File(path).readAsBytes();
  } catch (_) {
    return null;
  }
}

/// Builds the bill as a PDF in the same format as the Windows app's standard layout.
Future<Uint8List> buildBillPdf(Map<String, dynamic> recMap) async {
  final r = Rec(recMap);
  final hdr = await loadHeader();
  final c = calc(r, hdr);
  final isInv = r.docType == 'invoice';
  final gst = c.gst;

  final regular = pw.Font.ttf(await rootBundle.load('assets/fonts/Poppins-Regular.ttf'));
  final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/Poppins-Bold.ttf'));
  final theme = pw.ThemeData.withFont(base: regular, bold: bold, italic: regular, boldItalic: bold);

  final prof = await Store.I.getJson('profile');
  final logo = prof['include_logo'] == '1' ? await _imageBytes('logo_path') : null;
  final sig = prof['include_signature'] == '1' ? await _imageBytes('sig_path') : null;
  final stamp = prof['include_stamp'] == '1' ? await _imageBytes('stamp_path') : null;

  final border = pw.TableBorder.all(width: 0.6);
  const small = pw.TextStyle(fontSize: 8.5);
  const norm = pw.TextStyle(fontSize: 9);

  pw.Widget cell(String text, {bool b = false, pw.Alignment al = pw.Alignment.centerLeft, double size = 9}) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(4),
      alignment: al,
      child: pw.Text(text, style: pw.TextStyle(fontSize: size, fontWeight: b ? pw.FontWeight.bold : pw.FontWeight.normal)),
    );
  }

  pw.Widget box(pw.Widget child, {pw.EdgeInsets pad = const pw.EdgeInsets.all(5)}) => pw.Container(
        width: double.infinity,
        decoration: pw.BoxDecoration(border: pw.Border.all(width: 0.6)),
        padding: pad,
        child: child,
      );

  // ---- header
  final headLines = <String>[hdr['address'] ?? ''];
  final contact = [
    if ((hdr['phone'] ?? '').isNotEmpty) 'Contact : ${hdr['phone']}',
    if ((hdr['email'] ?? '').isNotEmpty) 'E-Mail : ${hdr['email']}',
  ].join(' | ');
  if (contact.isNotEmpty) headLines.add(contact);
  final ids = <String>[];
  if (gst && (hdr['gstin'] ?? '').isNotEmpty) ids.add('GSTIN : ${hdr['gstin']}');
  if ((hdr['state'] ?? '').isNotEmpty) {
    ids.add('State Name : ${hdr['state']}' + ((hdr['state_code'] ?? '').isNotEmpty ? ', Code : ${hdr['state_code']}' : ''));
  }
  if (ids.isNotEmpty) headLines.add(ids.join(', '));
  if ((hdr['pan'] ?? '').isNotEmpty) headLines.add('PAN No : ${hdr['pan']}');

  final copy = r.fv('copy_label');
  final title = (gst ? 'GST ' : '') + (isInv ? 'INVOICE' : 'QUOTATION') + (copy.isNotEmpty ? ' ($copy)' : '');

  pw.Widget kv(String label, String value, {bool boldValue = true}) => pw.RichText(
        text: pw.TextSpan(style: norm, children: [
          pw.TextSpan(text: '$label : '),
          pw.TextSpan(text: _shown(label, value), style: pw.TextStyle(fontWeight: boldValue ? pw.FontWeight.bold : pw.FontWeight.normal)),
        ]),
      );

  // ---- reference block
  pw.Widget refBlock;
  if (isInv) {
    pw.Widget pairRow(String l, String v, String? dl, String? dv) {
      if (dl == null) return pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 1.2), child: kv(l, v));
      return pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 1.2),
        child: pw.Row(children: [pw.Expanded(flex: 62, child: kv(l, v)), pw.Expanded(flex: 38, child: kv(dl, dv ?? ''))]),
      );
    }

    final lab = (String k, String d) => r.field(k)?['label'] != null ? '${r.field(k)!['label']}' : d;
    final left = <pw.Widget>[
      pairRow('Invoice No', r.id, 'Date', r.dv('date')),
      pairRow(lab('eway_no', 'e-Way Bill No'), r.dv('eway_no'), 'Date', r.dv('eway_date')),
      pairRow(lab('challan_no', 'Challan No'), r.dv('challan_no'), 'Date', r.dv('challan_date')),
      pairRow(lab('order_no', 'Order No'), r.dv('order_no'), 'Date', r.dv('order_date')),
      pairRow(lab('terms_payment', 'Terms of Payment'), r.dv('terms_payment'), null, null),
    ];
    final right = <pw.Widget>[
      pairRow(lab('transporter', 'Transporter'), r.dv('transporter'), null, null),
      pairRow(lab('lr_no', 'L.R. No'), r.dv('lr_no'), 'Date', r.dv('lr_date')),
      pairRow(lab('destination', 'Destination'), r.dv('destination'), null, null),
      pairRow(lab('vehicle_no', 'Vehicle No'), r.dv('vehicle_no'), null, null),
      pairRow(lab('terms_delivery', 'Terms of Delivery'), r.dv('terms_delivery'), null, null),
    ];
    const known = {
      'date', 'day', 'time', 'copy_label', 'eway_no', 'eway_date', 'challan_no', 'challan_date', 'order_no',
      'order_date', 'terms_payment', 'transporter', 'lr_no', 'lr_date', 'destination', 'vehicle_no', 'terms_delivery'
    };
    for (final f in r.fields) {
      if (!known.contains(f['key']) && (f['section'] == 'meta' || f['section'] == 'transport') && r.shownValue(f).isNotEmpty) {
        (f['section'] == 'meta' ? left : right).add(pairRow('${f['label']}', r.shownValue(f), null, null));
      }
    }
    refBlock = pw.Container(
      decoration: pw.BoxDecoration(border: pw.Border.all(width: 0.6)),
      padding: const pw.EdgeInsets.all(4),
      child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Expanded(child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: left)),
        pw.SizedBox(width: 6),
        pw.Expanded(child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: right)),
      ]),
    );
  } else {
    final left = <pw.Widget>[
      pw.Text('Quotation No : ${r.id}', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
    ];
    final right = <pw.Widget>[];
    for (final k in ['terms_payment', 'subject']) {
      final f = r.field(k);
      if (f != null && r.shownValue(f).isNotEmpty) left.add(pw.Text('${f['label']} : ${r.shownValue(f)}', style: norm));
    }
    for (final k in ['date', 'day', 'time', 'valid_until']) {
      final f = r.field(k);
      if (f != null && r.shownValue(f).isNotEmpty) right.add(pw.Text('${f['label']} : ${r.shownValue(f)}', style: norm));
    }
    refBlock = pw.Container(
      decoration: pw.BoxDecoration(border: pw.Border.all(width: 0.6)),
      padding: const pw.EdgeInsets.all(5),
      child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Expanded(child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: left)),
        pw.Expanded(child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: right)),
      ]),
    );
  }

  // ---- parties
  pw.Widget party(String title, String name, List<List<List<String>>> lines) {
    return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.Text(title, style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
      if (name.isNotEmpty) pw.Text(name, style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
      for (final line in lines)
        pw.Text(line.map((p) => '${p[0]} : ${_shown(p[0], p[1])}').join('  '), style: small),
    ]);
  }

  final billedLines = <List<List<String>>>[
    [['Address', r.dv('r_address')]],
    if (r.dv('r_city').isNotEmpty) [['City', r.dv('r_city')]],
    [['State', r.dv('r_state')], ['Code', r.dv('r_state_code')]],
    [['GSTIN', r.dv('r_gstin')], ['PAN', r.dv('r_pan')]],
    [['PIN Code', r.dv('r_pin')], ['Mob No', r.dv('r_phone')]],
    if (r.dv('r_email').isNotEmpty) [['E-mail', r.dv('r_email')]],
  ];
  const rKnown = {'r_name', 'r_address', 'r_city', 'r_state', 'r_state_code', 'r_gstin', 'r_pan', 'r_pin', 'r_phone', 'r_email'};
  for (final f in r.fields) {
    if (f['section'] == 'receiver' && !rKnown.contains(f['key']) && r.shownValue(f).isNotEmpty) {
      billedLines.add([['${f['label']}', r.shownValue(f)]]);
    }
  }
  final billed = party('Details of Receiver (Billed to)', r.dv('r_name'), billedLines);
  pw.Widget partiesBlock;
  if (isInv) {
    final hasShip = ['s_name', 's_address', 's_state', 's_gstin', 's_pin', 's_phone'].any((k) => r.dv(k).isNotEmpty);
    final same = r.fv('ship_same') == 'true';
    final shipped = (hasShip && !same)
        ? party('Details of Consignee (Shipped to)', r.dv('s_name'), [
            [['Address', r.dv('s_address')]],
            [['State', r.dv('s_state')]],
            [['GSTIN', r.dv('s_gstin')]],
            [['PIN Code', r.dv('s_pin')], ['Mob No', r.dv('s_phone')]],
          ])
        : party('Details of Consignee (Shipped to)', r.dv('r_name'), billedLines);
    partiesBlock = pw.Container(
      decoration: pw.BoxDecoration(border: pw.Border.all(width: 0.6)),
      padding: const pw.EdgeInsets.all(5),
      child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Expanded(child: billed),
        pw.SizedBox(width: 8),
        pw.Expanded(child: shipped),
      ]),
    );
  } else {
    partiesBlock = box(billed);
  }

  // ---- extras
  final extras = [
    for (final f in r.fields)
      if (!['meta', 'receiver', 'consignee', 'transport', 'notes'].contains(f['section']) && r.shownValue(f).isNotEmpty) f
  ];

  // ---- items
  final cols = <String>['Sl No', 'Description of Goods', 'HSN/SAC'];
  if (gst) cols.add('GST Rate');
  final showUnit = c.lines.any((l) => l.unit.isNotEmpty);
  cols.add('Qty');
  if (showUnit) cols.add('per');
  cols.add('Rate${c.incl ? ' (Incl. Tax)' : ''}');
  final showDisc = c.lines.any((l) => l.disc != 0);
  if (showDisc) cols.add('Disc %');
  cols.add('Amount');
  final rightCols = {'Qty', 'Amount', 'Disc %', 'GST Rate'}..addAll(cols.where((x) => x.startsWith('Rate')));
  final rows = <List<String>>[];
  for (var i = 0; i < c.lines.length; i++) {
    final l = c.lines[i];
    rows.add([
      '${i + 1}', l.desc, l.hsn,
      if (gst) '${fmtNum(l.gst)} %',
      fmtNum(l.qty),
      if (showUnit) l.unit,
      money(l.rate),
      if (showDisc) fmtNum(l.disc),
      money(l.amount),
    ]);
  }
  final widths = <int, pw.TableColumnWidth>{};
  for (var i = 0; i < cols.length; i++) {
    final n = cols[i];
    widths[i] = n == 'Description of Goods'
        ? const pw.FlexColumnWidth(4.2)
        : n == 'Sl No'
            ? const pw.FlexColumnWidth(0.9)
            : n == 'HSN/SAC'
                ? const pw.FlexColumnWidth(1.6)
                : n == 'Amount' || n.startsWith('Rate')
                    ? const pw.FlexColumnWidth(1.8)
                    : const pw.FlexColumnWidth(1.2);
  }

  // ---- totals
  final totals = <List<String>>[];
  if (gst) {
    totals.add(['Sub Total', money(c.subtotal)]);
    if (c.intra) {
      totals.add(['CGST', money(q2(c.tax / 2))]);
      totals.add(['SGST', money(q2(c.tax - q2(c.tax / 2)))]);
    } else {
      totals.add(['IGST', money(c.tax)]);
    }
  }
  if (c.roundOff != 0) {
    if (!gst) totals.add(['Total', money(c.subtotal)]);
    totals.add(['Round Off', money(c.roundOff)]);
  }
  final bank = <List<String>>[];
  if ((hdr['bank_name'] ?? '').isNotEmpty || (hdr['bank_acno'] ?? '').isNotEmpty) {
    for (final e in [
      ['Holder\'s Name', 'bank_holder'], ['Bank Name', 'bank_name'], ['Branch', 'bank_branch'],
      ['A/c No', 'bank_acno'], ['IFSC Code', 'bank_ifsc']
    ]) {
      if ((hdr[e[1]] ?? '').isNotEmpty) bank.add([e[0], hdr[e[1]]!]);
    }
  }

  // ---- GST summary
  pw.Widget? gstSummary;
  if (gst) {
    final gcols = ['HSN/SAC', 'Taxable Value', ...(c.intra ? ['CGST Rate', 'CGST Amt', 'SGST Rate', 'SGST Amt'] : ['IGST Rate', 'IGST Amt']), 'Total Tax'];
    final grows = <List<String>>[];
    for (final g in c.groups) {
      final tx = q2(g.tax);
      final half = q2(tx / 2);
      grows.add([
        g.hsn.isEmpty ? '-' : g.hsn,
        money(q2(g.taxable)),
        if (c.intra) ...['${fmtNum(g.gst / 2)}%', money(half), '${fmtNum(g.gst / 2)}%', money(q2(tx - half))] else ...['${fmtNum(g.gst)}%', money(tx)],
        money(tx),
      ]);
    }
    final tot = [
      'Total', money(c.subtotal),
      if (c.intra) ...['', money(q2(c.tax / 2)), '', money(q2(c.tax - q2(c.tax / 2)))] else ...['', money(c.tax)],
      money(c.tax),
    ];
    gstSummary = pw.Column(children: [
      pw.Table(border: border, children: [
        pw.TableRow(children: [for (final g in gcols) cell(g, b: true, al: pw.Alignment.center, size: 8)]),
        for (final row in [...grows, tot]) pw.TableRow(children: [for (final v in row) cell(v, al: pw.Alignment.centerRight, size: 8)]),
      ]),
      box(pw.Text('Tax Amount (in words) : ${amountInWords(c.tax)}', style: small)),
    ]);
  }

  final terms = r.fv('terms');
  final notes = r.fv('notes');
  final signatory = hdr['signatory'] ?? 'Authorised Signatory';

  final doc = pw.Document(theme: theme);
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(34),
    build: (ctx) => [
      pw.Container(
        width: double.infinity,
        decoration: pw.BoxDecoration(border: pw.Border.all(width: 0.6)),
        padding: const pw.EdgeInsets.all(6),
        child: pw.Row(children: [
          if (logo != null) pw.Container(width: 60, height: 60, child: pw.Image(pw.MemoryImage(logo), fit: pw.BoxFit.contain)),
          pw.Expanded(
            child: pw.Column(children: [
              pw.Text(hdr['business_name'] ?? '', style: pw.TextStyle(fontSize: 17, fontWeight: pw.FontWeight.bold)),
              pw.SizedBox(height: 2),
              for (final l in headLines) pw.Text(l, textAlign: pw.TextAlign.center, style: norm),
            ]),
          ),
          if (logo != null) pw.SizedBox(width: 60),
        ]),
      ),
      box(pw.Center(child: pw.Text(title, style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold))), pad: const pw.EdgeInsets.all(6)),
      refBlock,
      partiesBlock,
      if (extras.isNotEmpty)
        pw.Table(border: border, columnWidths: const {0: pw.FlexColumnWidth(1), 1: pw.FlexColumnWidth(2.3)}, children: [
          for (final f in extras) pw.TableRow(children: [cell('${f['label']}', b: true), cell(r.shownValue(f))]),
        ]),
      pw.SizedBox(height: 4),
      pw.Table(
        border: border,
        columnWidths: widths,
        children: [
          pw.TableRow(children: [
            for (final h in cols) cell(h, b: true, al: rightCols.contains(h) ? pw.Alignment.centerRight : pw.Alignment.centerLeft)
          ]),
          for (final row in rows)
            pw.TableRow(children: [
              for (var i = 0; i < row.length; i++)
                cell(row[i], al: rightCols.contains(cols[i]) ? pw.Alignment.centerRight : pw.Alignment.centerLeft)
            ]),
        ],
      ),
      pw.Container(
        decoration: pw.BoxDecoration(border: pw.Border.all(width: 0.6)),
        child: pw.Column(children: [
          pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Expanded(
              flex: 55,
              child: pw.Padding(
                padding: const pw.EdgeInsets.all(5),
                child: bank.isEmpty
                    ? pw.SizedBox()
                    : pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                        pw.Text('Company\'s Bank Details', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
                        for (final b in bank) pw.Text('${b[0]} : ${b[1]}', style: norm),
                      ]),
              ),
            ),
            pw.Expanded(
              flex: 45,
              child: pw.Padding(
                padding: const pw.EdgeInsets.all(5),
                child: pw.Column(children: [
                  for (final t in totals)
                    pw.Row(mainAxisAlignment: pw.MainAxisAlignment.end, children: [
                      pw.Expanded(child: pw.Text(t[0], textAlign: pw.TextAlign.right, style: norm)),
                      pw.SizedBox(width: 80, child: pw.Text(t[1], textAlign: pw.TextAlign.right, style: norm)),
                    ]),
                ]),
              ),
            ),
          ]),
          pw.Divider(height: 0, thickness: 0.6),
          pw.Align(
            alignment: pw.Alignment.centerRight,
            child: pw.Padding(
              padding: const pw.EdgeInsets.all(5),
              child: pw.Text('Grand Total   ₹ ${money(c.grand)}', style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
            ),
          ),
        ]),
      ),
      box(pw.RichText(
        text: pw.TextSpan(style: norm, children: [
          pw.TextSpan(text: 'Amount Chargeable (in words) : ', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
          pw.TextSpan(text: amountInWords(c.grand)),
        ]),
      )),
      if (gstSummary != null) gstSummary,
      if (notes.isNotEmpty)
        box(pw.RichText(
          text: pw.TextSpan(style: norm, children: [
            pw.TextSpan(text: 'Notes : ', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
            pw.TextSpan(text: notes),
          ]),
        )),
      pw.Container(
        decoration: pw.BoxDecoration(border: pw.Border.all(width: 0.6)),
        padding: const pw.EdgeInsets.all(5),
        child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
          pw.Expanded(
            flex: 65,
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              if (terms.isNotEmpty) pw.Text('Terms & Conditions:', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
              if (terms.isNotEmpty) pw.Text(terms, style: norm),
            ]),
          ),
          pw.Expanded(
            flex: 35,
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
              if (stamp != null || sig != null)
                pw.Row(mainAxisAlignment: pw.MainAxisAlignment.end, children: [
                  if (stamp != null) pw.Container(height: 62, child: pw.Image(pw.MemoryImage(stamp))),
                  if (stamp != null && sig != null) pw.SizedBox(width: 6),
                  if (sig != null) pw.Container(height: 42, child: pw.Image(pw.MemoryImage(sig))),
                ])
              else
                pw.SizedBox(height: 50),
              pw.Text(signatory, style: norm),
            ]),
          ),
        ]),
      ),
    ],
  ));
  return doc.save();
}
