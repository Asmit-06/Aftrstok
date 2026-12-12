import 'package:intl/intl.dart';

/// Shared display formatting. Every helper renders an em dash for missing
/// values instead of inventing a number.

final NumberFormat _inr =
    NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);

/// PDF standard fonts have no ₹ glyph, so the generated report uses the ISO
/// code with the same Indian grouping and two decimals.
final NumberFormat _inrPdf =
    NumberFormat.currency(locale: 'en_IN', symbol: 'INR ', decimalDigits: 2);

final DateFormat _absolute = DateFormat('d MMM y, HH:mm');

num? toNum(dynamic value) {
  if (value == null) return null;
  if (value is num) return value;
  return num.tryParse(value.toString());
}

/// `₹12,345.60` with Indian digit grouping; `—` when the value is absent.
String money(dynamic value) {
  final n = toNum(value);
  return n == null ? '—' : _inr.format(n);
}

String moneyPdf(dynamic value) {
  final n = toNum(value);
  return n == null ? '—' : _inrPdf.format(n);
}

/// Two-decimal number without a unit (the unit is rendered separately).
String fixed2(dynamic value) {
  final n = toNum(value);
  return n == null ? '—' : n.toStringAsFixed(2);
}

/// `12.30 kg`; `—` when the value is absent. NumText splits the unit off.
String kg(dynamic value) {
  final n = toNum(value);
  return n == null ? '—' : '${n.toStringAsFixed(2)} kg';
}

DateTime? parseTs(dynamic value) {
  if (value == null) return null;
  if (value is DateTime) return value.toLocal();
  return DateTime.tryParse(value.toString())?.toLocal();
}

/// Relative under one hour (`12s ago`, `4m ago`), absolute after.
String relTime(dynamic value, {DateTime? now}) {
  final ts = parseTs(value);
  if (ts == null) return '—';
  final diff = (now ?? DateTime.now()).difference(ts);
  if (diff.isNegative || diff.inSeconds < 1) return 'just now';
  if (diff.inSeconds < 60) return '${diff.inSeconds}s ago';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  return _absolute.format(ts);
}

String absTime(dynamic value) {
  final ts = parseTs(value);
  return ts == null ? '—' : _absolute.format(ts);
}

String shortId(dynamic id) {
  final s = id?.toString() ?? '';
  if (s.isEmpty) return '—';
  return s.length <= 8 ? s : s.substring(0, 8);
}

String categoryName(dynamic c) => switch (c?.toString()) {
      'CITRUS_PEEL' => 'Citrus peel',
      'COFFEE_GROUNDS' => 'Spent coffee grounds',
      'USED_OIL' => 'Used cooking oil',
      _ => c?.toString() ?? 'Unknown',
    };

/// Honest label for `BinOut.verdict_source` / `VerifyResponse.source`.
String? verdictSourceLabel(dynamic source) => switch (source?.toString()) {
      'LIVE' => 'AI verdict',
      'FALLBACK_CACHE' => 'Deterministic fallback',
      null || '' => null,
      final other => other,
    };
