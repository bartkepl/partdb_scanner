// Helpers for part stock amounts. Part-DB stores amounts as floats
// (e.g. meters of wire, grams of solder), so they must never be truncated.

/// Formats an amount without a trailing ".0" for whole numbers and with at
/// most 3 decimal places otherwise (e.g. 12 → "12", 2.5 → "2.5").
String formatAmount(double value) {
  if (value == value.roundToDouble()) return value.toInt().toString();
  return value
      .toStringAsFixed(3)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
}

/// Parses user input, accepting both "2.5" and "2,5". Returns null for
/// invalid or negative values.
double? parseAmount(String input) {
  final v = double.tryParse(input.trim().replaceAll(',', '.'));
  if (v == null || v.isNaN || v.isInfinite || v < 0) return null;
  return v;
}
