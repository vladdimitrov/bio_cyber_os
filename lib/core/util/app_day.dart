import 'package:flutter/widgets.dart';

/// The current calendar day, checked again whenever the app comes back to the
/// foreground, so screens left open overnight do not stay on yesterday.
class AppDay {
  AppDay._();

  static final ValueNotifier<DateTime> today = ValueNotifier<DateTime>(
    _dateOnly(DateTime.now()),
  );
  static DateTime _previous = today.value;
  static AppLifecycleListener? _lifecycle;

  static void start() {
    _lifecycle ??= AppLifecycleListener(onResume: check);
  }

  static void check([DateTime? now]) {
    final next = _dateOnly(now ?? DateTime.now());
    if (next == today.value) return;
    _previous = today.value;
    today.value = next;
  }

  /// For listeners of [today]: the new day if [selected] was on the old
  /// "today", or null if the user had picked another date, which stays.
  static DateTime? rollover(DateTime selected) =>
      _dateOnly(selected) == _previous ? today.value : null;

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);
}
