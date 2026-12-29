import 'package:supabase_flutter/supabase_flutter.dart';

/// Hours of sleep from user input: `7`, `7.5`, `7,5` or `7:30`.
/// Null when the text is not a duration between 0 and 24 hours.
double? parseSleepHours(String raw) {
  final text = raw.trim().replaceAll(',', '.');
  double? hours;
  final clock = RegExp(r'^(\d{1,2}):([0-5]\d)$').firstMatch(text);
  if (clock != null) {
    hours = int.parse(clock[1]!) + int.parse(clock[2]!) / 60;
  } else if (RegExp(r'^\d{1,2}(\.\d+)?$').hasMatch(text)) {
    hours = double.parse(text);
  }
  if (hours == null || hours > 24) return null;
  return (hours * 100).round() / 100;
}

/// `7.0` -> `7`, `7.50` -> `7.5`.
String formatSleepHours(num hours) {
  final text = hours.toStringAsFixed(2);
  return text.replaceFirst(RegExp(r'\.?0+$'), '');
}

/// Saves a check-in. If the database does not have the `mood` and
/// `sleep_hours` columns yet, saves the same values as lines in the notes, so
/// that nothing the user entered is lost.
Future<void> saveCheckIn({
  required Map<String, dynamic> payload,
  required List<String> fallbackLines,
  required Future<void> Function(Map<String, dynamic> payload) write,
}) async {
  try {
    await write(payload);
  } on PostgrestException catch (e) {
    // PGRST204: PostgREST does not know a column in the payload.
    final missing = e.code == 'PGRST204' &&
        (e.message.contains("'mood'") || e.message.contains("'sleep_hours'"));
    if (!missing) rethrow;
    final retry = Map<String, dynamic>.of(payload)
      ..remove('mood')
      ..remove('sleep_hours');
    if (fallbackLines.isNotEmpty) {
      final notes = (retry['notes'] ?? '').toString();
      retry['notes'] = [...fallbackLines, if (notes.isNotEmpty) notes].join('\n');
    }
    await write(retry);
  }
}
