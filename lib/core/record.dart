import 'dart:convert';

import 'store.dart';
import 'util.dart';

/// One input on the bill form (mirrors the desktop app's default field list).
class FieldDef {
  final String key, label, type, def, section, options;
  const FieldDef(this.key, this.label, this.type, this.def, this.section, [this.options = '']);
}

const Map<String, String> kSections = {
  'meta': 'Bill details',
  'receiver': 'Customer (billed to)',
  'consignee': 'Shipping (shipped to)',
  'transport': 'Transport',
  'notes': 'Notes & terms',
  'extra': 'Additional details',
};

const String _invTerms =
    'We declare that this invoice shows the actual price of the goods described and that all particulars are true and correct.';
const String _quoTerms =
    'This quotation is valid for the period mentioned above. Prices are subject to change without prior notice.';

List<FieldDef> fieldDefs(String docType) {
  final inv = docType == 'invoice';
  return [
    const FieldDef('date', 'Date', 'date', '@today', 'meta'),
    const FieldDef('day', 'Day', 'text', '@day', 'meta'),
    const FieldDef('time', 'Time', 'time', '@now', 'meta'),
    if (inv) ...const [
      FieldDef('copy_label', 'Copy Type', 'dropdown', 'ORIGINAL FOR RECIPIENT', 'meta',
          'ORIGINAL FOR RECIPIENT|DUPLICATE FOR TRANSPORTER|TRIPLICATE FOR SUPPLIER'),
      FieldDef('eway_no', 'e-Way Bill No', 'text', '', 'meta'),
      FieldDef('eway_date', 'Date', 'date', '', 'meta'),
      FieldDef('challan_no', 'Challan No', 'text', '', 'meta'),
      FieldDef('challan_date', 'Date', 'date', '', 'meta'),
      FieldDef('order_no', 'Order No', 'text', '', 'meta'),
      FieldDef('order_date', 'Date', 'date', '', 'meta'),
    ] else ...const [
      FieldDef('valid_until', 'Valid Until', 'date', '', 'meta'),
      FieldDef('subject', 'Subject / Reference', 'text', '', 'meta'),
    ],
    const FieldDef('terms_payment', 'Terms of Payment', 'text', '', 'meta'),
    const FieldDef('r_name', 'Name', 'text', '', 'receiver'),
    const FieldDef('r_address', 'Address', 'paragraph', '', 'receiver'),
    const FieldDef('r_city', 'City', 'text', '', 'receiver'),
    const FieldDef('r_state', 'State', 'text', 'Karnataka', 'receiver'),
    const FieldDef('r_state_code', 'State Code', 'text', '29', 'receiver'),
    const FieldDef('r_pin', 'PIN Code', 'text', '', 'receiver'),
    const FieldDef('r_gstin', 'GSTIN', 'text', '', 'receiver'),
    const FieldDef('r_pan', 'PAN', 'text', '', 'receiver'),
    const FieldDef('r_phone', 'Phone', 'text', '', 'receiver'),
    const FieldDef('r_email', 'Email', 'text', '', 'receiver'),
    if (inv) ...const [
      FieldDef('ship_same', 'Shipping same as billing', 'checkbox', '', 'consignee'),
      FieldDef('s_name', 'Name', 'text', '', 'consignee'),
      FieldDef('s_address', 'Address', 'paragraph', '', 'consignee'),
      FieldDef('s_state', 'State', 'text', '', 'consignee'),
      FieldDef('s_pin', 'PIN Code', 'text', '', 'consignee'),
      FieldDef('s_gstin', 'GSTIN', 'text', '', 'consignee'),
      FieldDef('s_phone', 'Phone', 'text', '', 'consignee'),
      FieldDef('transporter', 'Transporter', 'text', '', 'transport'),
      FieldDef('lr_no', 'L.R. No', 'text', '', 'transport'),
      FieldDef('lr_date', 'Date', 'date', '', 'transport'),
      FieldDef('destination', 'Destination', 'text', '', 'transport'),
      FieldDef('vehicle_no', 'Vehicle No', 'text', '', 'transport'),
      FieldDef('terms_delivery', 'Terms of Delivery', 'text', '', 'transport'),
    ],
    const FieldDef('notes', 'Notes', 'paragraph', '', 'notes'),
    FieldDef('terms', 'Terms & Conditions', 'paragraph', inv ? _invTerms : _quoTerms, 'notes'),
  ];
}

String resolveDefault(String d) {
  final now = DateTime.now();
  if (d == '@today') return isoDate(now);
  if (d == '@day') return kDays[now.weekday - 1];
  if (d == '@now') return '${two(now.hour)}:${two(now.minute)}';
  return d;
}

/// Convenience accessors over a bill record (a plain JSON map, identical to the desktop app's).
class Rec {
  final Map<String, dynamic> m;
  Rec(this.m);

  String get docType => '${m['doc_type'] ?? 'invoice'}';
  String get id => '${m['id'] ?? ''}';
  bool get isDraft => m['status'] == 'draft';
  bool get gst => m['gst'] == true;
  String get taxType => '${m['tax_type'] ?? ''}';
  List<Map<String, dynamic>> get items =>
      ((m['items'] ?? []) as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  List<Map<String, dynamic>> get fields =>
      ((m['fields'] ?? []) as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();

  Map<String, dynamic>? field(String key) {
    for (final f in fields) {
      if (f['key'] == key) return f;
    }
    return null;
  }

  String fv(String key) => '${field(key)?['value'] ?? ''}'.trim();

  /// Value as it prints (dates dd-mm-yyyy, times 12-hour).
  String shownValue(Map<String, dynamic> f) {
    final v = '${f['value'] ?? ''}'.trim();
    if (v.isEmpty) return '';
    final t = f['type'];
    if (t == 'date') return dmy(v);
    if (t == 'time') {
      final parts = v.split(':');
      if (parts.length >= 2) {
        final h = int.tryParse(parts[0]) ?? 0;
        return '${two(h % 12 == 0 ? 12 : h % 12)}:${parts[1]} ${h >= 12 ? 'PM' : 'AM'}';
      }
    }
    if (t == 'checkbox') return v == 'true' ? 'Yes' : '';
    return v;
  }

  String dv(String key) {
    final f = field(key);
    return f == null ? '' : shownValue(f);
  }
}

class CalcLine {
  final String desc, hsn, unit;
  final double qty, rate, disc, gst, amount, tax;
  CalcLine(this.desc, this.hsn, this.unit, this.qty, this.rate, this.disc, this.gst, this.amount, this.tax);
}

class CalcGroup {
  final String hsn;
  final double gst;
  double taxable = 0, tax = 0;
  CalcGroup(this.hsn, this.gst);
}

class Calc {
  final List<CalcLine> lines;
  final List<CalcGroup> groups;
  final double subtotal, tax, raw, grand, roundOff;
  final bool intra, gst, incl;
  Calc(this.lines, this.groups, this.subtotal, this.tax, this.raw, this.grand, this.roundOff, this.intra, this.gst, this.incl);
}

/// Same arithmetic as the desktop app: optional "rates include GST", GST per line, grouped by HSN/rate,
/// CGST+SGST or IGST by the bill's tax type, and rounding to whole rupees.
Calc calc(Rec r, Map<String, String> hdr) {
  final gst = r.gst;
  final incl = gst && r.m['price_incl'] == true;
  final lines = <CalcLine>[];
  final groups = <String, CalcGroup>{};
  for (final it in r.items) {
    final desc = '${it['desc'] ?? ''}'.trim();
    if (desc.isEmpty) continue;
    final qtyRaw = toD(it['qty']);
    final qty = qtyRaw == 0 ? 1.0 : qtyRaw;
    final rate = toD(it['rate']);
    final disc = toD(it['disc']);
    final g = gst ? toD(it['gst']) : 0.0;
    final net = qty * rate * (1 - disc / 100);
    final taxable = incl ? q2(net / (1 + g / 100)) : q2(net);
    final tax = gst ? q2(taxable * g / 100) : 0.0;
    final hsn = '${it['hsn'] ?? ''}';
    lines.add(CalcLine('${it['desc']}', hsn, '${it['unit'] ?? ''}', qty, rate, disc, g, taxable, tax));
    final gr = groups.putIfAbsent('$hsn|$g', () => CalcGroup(hsn, g));
    gr.taxable += taxable;
    gr.tax += tax;
  }
  final subtotal = lines.fold<double>(0, (a, l) => a + l.amount);
  final tax = lines.fold<double>(0, (a, l) => a + l.tax);
  bool intra;
  final tt = r.taxType;
  if (tt == 'igst' || tt == 'gst') {
    intra = tt == 'gst';
  } else {
    final rc = r.fv('r_state_code');
    intra = rc.isEmpty || rc == (hdr['state_code'] ?? '');
  }
  final raw = q2(subtotal + tax);
  final grand = (raw + 1e-7).roundToDouble();
  return Calc(lines, groups.values.toList(), q2(subtotal), q2(tax), raw, grand, q2(grand - raw), intra, gst, incl);
}

// ---------------------------------------------------------------- business header / settings
const Map<String, String> kDefaultHeader = {
  'business_name': 'GANGU TECH SOLUTIONS',
  'address':
      'KHATA NO.4230/3980, GOWRAMMA, HOUSE NUMBER 1, 501 A MAIN ROAD, KMRP WARD, KASABA HOBLI, GUBBI TALUK, 14 GATTI LAYOUT, Tumakuru, Karnataka, 572216',
  'phone': '',
  'email': 'gangutechsolutions2026@gmail.com',
  'gstin': '29CCTPG0257N1ZY',
  'pan': 'CCTPG0257N',
  'state': 'Karnataka',
  'state_code': '29',
  'bank_holder': '',
  'bank_name': '',
  'bank_branch': '',
  'bank_acno': '',
  'bank_ifsc': '',
  'signatory': 'Authorised Signatory',
};

Future<Map<String, String>> loadHeader() async {
  final saved = await Store.I.getJson('header');
  return {for (final e in kDefaultHeader.entries) e.key: '${saved[e.key] ?? e.value}'};
}

Future<void> saveHeader(Map<String, String> h) => Store.I.setJson('header', h);

/// A fresh, empty bill with the form's defaults filled in.
Map<String, dynamic> newBill(String docType) {
  final fields = <Map<String, dynamic>>[];
  for (final d in fieldDefs(docType)) {
    final v = resolveDefault(d.def);
    if (v.isNotEmpty) fields.add({'key': d.key, 'label': d.label, 'type': d.type, 'section': d.section, 'value': v});
  }
  return {
    'id': '',
    'doc_type': docType,
    'status': 'draft',
    'gst': false,
    'tax_type': 'gst',
    'price_incl': false,
    'created': DateTime.now().toIso8601String().split('.').first,
    'fields': fields,
    'items': <Map<String, dynamic>>[],
    'cloud': '',
  };
}

String encodeRec(Map<String, dynamic> m) => jsonEncode(m);
