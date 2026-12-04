import 'dart:convert';

const String kEpoch = '1970-01-01T00:00:00.000+00:00';

/// Same timestamp format the desktop app writes (UTC, milliseconds, +00:00) so that
/// "newest wins" comparisons between phone and PC are plain string comparisons.
String utcNow() {
  final d = DateTime.now().toUtc();
  String p(int n, [int w = 2]) => n.toString().padLeft(w, '0');
  return '${p(d.year, 4)}-${p(d.month)}-${p(d.day)}T${p(d.hour)}:${p(d.minute)}:${p(d.second)}.${p(d.millisecond, 3)}+00:00';
}

double toD(dynamic v) {
  if (v is num) return v.toDouble();
  return double.tryParse('${v ?? ''}'.trim().replaceAll(',', '')) ?? 0;
}

/// Round half up to 2 decimals (the desktop app uses ROUND_HALF_UP).
double q2(double v) {
  final x = v * 100;
  return (x + (x >= 0 ? 1e-7 : -1e-7)).roundToDouble() / 100;
}

String fmtNum(double v) {
  if (v == v.roundToDouble()) return v.toStringAsFixed(0);
  var s = v.toStringAsFixed(2);
  while (s.endsWith('0')) {
    s = s.substring(0, s.length - 1);
  }
  return s;
}

/// Indian digit grouping with two decimals: 1,23,456.00
String money(double v) {
  final neg = v < 0;
  final s = v.abs().toStringAsFixed(2);
  final parts = s.split('.');
  var ip = parts[0];
  if (ip.length > 3) {
    final last3 = ip.substring(ip.length - 3);
    var rest = ip.substring(0, ip.length - 3);
    final groups = <String>[];
    while (rest.length > 2) {
      groups.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) groups.insert(0, rest);
    ip = '${groups.join(',')},$last3';
  }
  return '${neg ? '-' : ''}$ip.${parts[1]}';
}

/// Python's urllib.parse.quote(s, safe='') - used so record file names match the desktop app exactly.
String pyQuote(String s) {
  final out = StringBuffer();
  for (final b in utf8.encode(s)) {
    final c = String.fromCharCode(b);
    if (RegExp(r'[A-Za-z0-9_.\-~]').hasMatch(c)) {
      out.write(c);
    } else {
      out.write('%${b.toRadixString(16).toUpperCase().padLeft(2, '0')}');
    }
  }
  return out.toString();
}

String pyUnquote(String s) => Uri.decodeComponent(s);

String safeName(String? s) {
  var t = (s ?? '').replaceAll(RegExp(r'[\\/:*?"<>|\r\n\t]+'), ' ').trim();
  t = t.replaceAll(RegExp(r'\s+'), ' ');
  if (t.length > 80) t = t.substring(0, 80);
  return t.isEmpty ? 'Customer' : t;
}

const List<String> kMonths = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October',
  'November', 'December'
];
const List<String> kDays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

String two(int n) => n.toString().padLeft(2, '0');
String isoDate(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${two(d.month)}-${two(d.day)}';
String dmy(String iso) {
  final d = DateTime.tryParse(iso);
  return d == null ? iso : '${two(d.day)}-${two(d.month)}-${d.year}';
}

// ---------------------------------------------------------------- number to words (Indian system)
const _ones = [
  'Zero', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine', 'Ten', 'Eleven',
  'Twelve', 'Thirteen', 'Fourteen', 'Fifteen', 'Sixteen', 'Seventeen', 'Eighteen', 'Nineteen'
];
const _tens = ['', '', 'Twenty', 'Thirty', 'Forty', 'Fifty', 'Sixty', 'Seventy', 'Eighty', 'Ninety'];

String _below1000(int n) {
  final out = <String>[];
  if (n >= 100) {
    out.add('${_ones[n ~/ 100]} Hundred');
    n %= 100;
  }
  if (n >= 20) {
    out.add(_tens[n ~/ 10] + (n % 10 == 0 ? '' : ' ${_ones[n % 10]}'));
  } else if (n > 0) {
    out.add(_ones[n]);
  }
  return out.join(' ');
}

String amountInWords(double amount) {
  final a = q2(amount);
  var rupees = a.floor();
  final paise = ((a - rupees) * 100).round();
  if (rupees == 0 && paise == 0) return 'INR Zero Only';
  final parts = <String>[];
  for (final div in [10000000, 100000, 1000]) {
    if (rupees >= div) {
      final name = div == 10000000 ? 'Crore' : (div == 100000 ? 'Lakh' : 'Thousand');
      parts.add('${_below1000(rupees ~/ div)} $name');
      rupees %= div;
    }
  }
  if (rupees > 0) parts.add(_below1000(rupees));
  var text = parts.isEmpty ? 'INR Zero' : 'INR ${parts.join(' ')}';
  if (paise > 0) text += ' and ${_below1000(paise)} Paise';
  return '$text Only';
}

/// The date a bill belongs to (its bill date, else the day it was created).
DateTime? recDate(Map<String, dynamic> r) {
  final d = DateTime.tryParse('${r['date'] ?? ''}');
  if (d != null) return d;
  return DateTime.tryParse('${r['created'] ?? ''}');
}
