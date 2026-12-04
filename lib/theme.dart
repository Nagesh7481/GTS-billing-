import 'package:flutter/material.dart';

const kInvoiceColor = Color(0xFF0984E3);
const kQuotationColor = Color(0xFF00B894);
const kDraftColor = Color(0xFFE17055);
const kPurchaseColor = Color(0xFFFDCB6E);

const List<Color> kSwatches = [
  Color(0xFF6C5CE7), Color(0xFF0984E3), Color(0xFF00B894), Color(0xFFE17055),
  Color(0xFFD63031), Color(0xFFE84393), Color(0xFF2D3436), Color(0xFFF39C12),
];

ThemeData buildTheme(Color accent, bool dark) {
  final scheme = ColorScheme.fromSeed(seedColor: accent, brightness: dark ? Brightness.dark : Brightness.light);
  final fill = dark ? const Color(0xFF2B2E3B) : Colors.white;
  final line = dark ? const Color(0xFF454963) : const Color(0xFFE1E4F0);
  OutlineInputBorder ob(Color c, [double w = 1]) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: c, width: w));
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: 'Poppins',
    scaffoldBackgroundColor: dark ? const Color(0xFF1E202B) : const Color(0xFFF4F6FB),
    appBarTheme: AppBarTheme(
      backgroundColor: dark ? const Color(0xFF252836) : Colors.white,
      foregroundColor: dark ? Colors.white : const Color(0xFF2B2D42),
      elevation: 0,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: fill,
      border: ob(line),
      enabledBorder: ob(line),
      focusedBorder: ob(accent, 1.6),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      isDense: true,
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: accent,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
  );
}

Color colorFor(String kind) {
  switch (kind) {
    case 'invoice':
      return kInvoiceColor;
    case 'quotation':
      return kQuotationColor;
    case 'purchase':
      return kPurchaseColor;
    default:
      return kDraftColor;
  }
}
