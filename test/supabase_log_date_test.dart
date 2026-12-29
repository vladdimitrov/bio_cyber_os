import 'package:bio_cyber_os/core/supabase_log_date.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('an entry at 01:00 local time belongs to that local day', () {
    final entry = DateTime(2026, 5, 12, 1);
    final iso = entry.toUtc().toIso8601String();
    final day = supabaseLocalDayUtcBounds(DateTime(2026, 5, 12));

    expect(entry.isBefore(DateTime.parse(day.gte)), isFalse);
    expect(entry.isBefore(DateTime.parse(day.lt)), isTrue);
    expect(supabaseLocalYmd(iso), '2026-05-12');
  });

  test('consecutive days share a boundary, with no gap or overlap', () {
    // Includes the EU daylight saving changes.
    for (final d in [
      DateTime(2026, 3, 29),
      DateTime(2026, 10, 25),
      DateTime(2026, 12, 31),
    ]) {
      final next = DateTime(d.year, d.month, d.day + 1);
      expect(
        supabaseLocalDayUtcBounds(d).lt,
        supabaseLocalDayUtcBounds(next).gte,
      );
    }
  });

  test('a range covers its first through last day', () {
    final first = DateTime(2026, 10, 20);
    final last = DateTime(2026, 10, 30);
    final range = supabaseLocalDayUtcBounds(first, last);
    expect(range.gte, supabaseLocalDayUtcBounds(first).gte);
    expect(range.lt, supabaseLocalDayUtcBounds(last).lt);
  });

  test('day list has every date once across a DST change', () {
    final days = localDaysInRange(DateTime(2026, 10, 30), DateTime(2026, 10, 20));
    expect(days.map((d) => d.day), [for (var i = 20; i <= 30; i++) i]);
  });

  test('invalid timestamps give null', () {
    expect(supabaseLocalYmd(null), isNull);
    expect(supabaseLocalYmd('not a date'), isNull);
  });
}
