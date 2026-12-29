import 'package:bio_cyber_os/features/vitals/mood_sleep.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('parses the usual ways to write hours of sleep', () {
    expect(parseSleepHours('7'), 7);
    expect(parseSleepHours(' 7,5 '), 7.5);
    expect(parseSleepHours('7.25'), 7.25);
    expect(parseSleepHours('7:30'), 7.5);
    expect(parseSleepHours('7:20'), 7.33);
    expect(parseSleepHours('0'), 0);
    expect(parseSleepHours('24'), 24);
  });

  test('rejects text that is not a duration', () {
    for (final raw in ['', '25', '24:30', '-1', '7:75', 'осем', '7h', '1e1']) {
      expect(parseSleepHours(raw), isNull, reason: raw);
    }
  });

  test('formats hours without trailing zeros', () {
    expect(formatSleepHours(7), '7');
    expect(formatSleepHours(10), '10');
    expect(formatSleepHours(0), '0');
    expect(formatSleepHours(7.5), '7.5');
    expect(formatSleepHours(7.33), '7.33');
  });

  const payload = {'mood': 3, 'sleep_hours': 7.5, 'notes': 'ok', 'spo2': 98};

  test('writes the columns once when they exist', () async {
    final writes = <Map<String, dynamic>>[];
    await saveCheckIn(
      payload: payload,
      fallbackLines: ['Mood 3/4'],
      write: (p) async => writes.add(p),
    );
    expect(writes, [payload]);
  });

  test('keeps the values in the notes when the columns are missing', () async {
    final writes = <Map<String, dynamic>>[];
    await saveCheckIn(
      payload: payload,
      fallbackLines: ['Mood 3/4', 'Sleep 7.5 h'],
      write: (p) async {
        if (p.containsKey('mood')) {
          throw const PostgrestException(
            message: "Could not find the 'mood' column of 'symptom_logs' in "
                'the schema cache',
            code: 'PGRST204',
          );
        }
        writes.add(p);
      },
    );
    expect(writes, [
      {'notes': 'Mood 3/4\nSleep 7.5 h\nok', 'spo2': 98},
    ]);
  });

  test('does not hide other errors', () {
    expect(
      saveCheckIn(
        payload: payload,
        fallbackLines: const [],
        write: (_) async =>
            throw const PostgrestException(message: 'denied', code: '42501'),
      ),
      throwsA(isA<PostgrestException>()),
    );
  });
}
