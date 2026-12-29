/// `YYYY-MM-DD` from the year/month/day of [localDay] (no timezone conversion).
String supabaseDateOnly(DateTime localDay) =>
    '${localDay.year}-${localDay.month.toString().padLeft(2, '0')}-${localDay.day.toString().padLeft(2, '0')}';

/// Half-open UTC range `[gte, lt)` covering the device-local calendar days
/// [firstDay] … [lastDay] (inclusive; one day when [lastDay] is omitted).
///
/// Use with `.gte(column, gte).lt(column, lt)` so logs match the day the user
/// sees in the date picker. Never filter with a `YYYY-MM-DDT00:00Z` string:
/// that is the UTC day, and moves entries near midnight to the wrong date.
({String gte, String lt}) supabaseLocalDayUtcBounds(
  DateTime firstDay, [
  DateTime? lastDay,
]) {
  final last = lastDay ?? firstDay;
  final start = DateTime(firstDay.year, firstDay.month, firstDay.day);
  // `day + 1` rather than adding 24 hours: DST days have 23 or 25 hours.
  final end = DateTime(last.year, last.month, last.day + 1);
  return (
    gte: start.toUtc().toIso8601String(),
    lt: end.toUtc().toIso8601String(),
  );
}

/// Every local calendar day from [start] to [end], inclusive, in order.
List<DateTime> localDaysInRange(DateTime start, DateTime end) {
  var a = DateTime(start.year, start.month, start.day);
  var b = DateTime(end.year, end.month, end.day);
  if (a.isAfter(b)) (a, b) = (b, a);
  return [
    for (var d = a; !d.isAfter(b); d = DateTime(d.year, d.month, d.day + 1)) d,
  ];
}

/// Device-local `YYYY-MM-DD` of a Postgres/ISO timestamp, or null if invalid.
String? supabaseLocalYmd(dynamic raw) {
  final t = DateTime.tryParse((raw ?? '').toString().trim());
  return t == null ? null : supabaseDateOnly(t.toLocal());
}
