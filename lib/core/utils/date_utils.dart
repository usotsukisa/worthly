/// Date & billing-period utilities for Worthly.
String monthKeyOf(DateTime dt) =>
    '${dt.year}-${dt.month.toString().padLeft(2, '0')}';

DateTime parseMonthKey(String monthKey) {
  final parts = monthKey.split('-');
  return DateTime(int.parse(parts[0]), int.parse(parts[1]), 1);
}

String shiftMonthKey(String monthKey, int deltaMonths) {
  final dt = parseMonthKey(monthKey);
  final shifted = DateTime(dt.year, dt.month + deltaMonths, 1);
  return monthKeyOf(shifted);
}

String formatMonthLabel(String monthKey) {
  final parts = monthKey.split('-');
  final year = int.parse(parts[0]);
  final month = int.parse(parts[1]);
  final now = DateTime.now();
  if (year != now.year) {
    return '$year年$month月';
  }
  return '$month月';
}

int daysInMonth(int year, int month) {
  return DateTime(year, month + 1, 0).day;
}

/// Clamps [billingDay] (1..31) to the actual last day of [year]-[month].
DateTime clampBillingDate(int year, int month, int billingDay) {
  final maxDay = daysInMonth(year, month);
  final day = billingDay.clamp(1, maxDay);
  return DateTime(year, month, day, 9, 0);
}

String dayKeyOf(DateTime dt) =>
    '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

String formatDayHeader(DateTime dt, {DateTime? referenceNow}) {
  final ref = referenceNow ?? DateTime.now();
  final refDate = DateTime(ref.year, ref.month, ref.day);
  final targetDate = DateTime(dt.year, dt.month, dt.day);
  final diff = refDate.difference(targetDate).inDays;
  final md = '${dt.month}月${dt.day}日';
  if (diff == 0) return '今天 · $md';
  if (diff == 1) return '昨天 · $md';
  if (diff == 2) return '前天 · $md';
  return md;
}
