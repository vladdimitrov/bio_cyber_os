import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../settings/notification_settings.dart';
import '../supabase_log_date.dart';
import 'notification_service.dart';
import 'vitality_notification_copy.dart';

/// Keeps the alarms on this phone equal to the reminders saved in the diary.
///
/// Screens save to the database and call [sync]; no screen has to remember
/// which alarm to move or cancel. Also runs on sign-in, sign-out, when
/// notifications are switched on or off, and when the app is opened, so
/// reminders return after a reinstall or on a new phone.
class ReminderSync {
  ReminderSync._();

  /// Android allows 500 alarms per app and iOS 64 notifications; the soonest
  /// ones are set and the rest follow when the app is next opened.
  static int get _limit =>
      defaultTargetPlatform == TargetPlatform.iOS ? 60 : 400;

  static bool _started = false;
  static bool _again = false;
  static Future<bool>? _running;

  @visibleForTesting
  static Future<List<UniversalReminder>> Function() load = _loadFromDiary;

  @visibleForTesting
  static List<Duration> retryDelays = const [
    Duration(seconds: 2),
    Duration(seconds: 6),
  ];

  static void start() {
    if (_started) return;
    _started = true;
    NotificationSettings.enabled.addListener(() => unawaited(sync()));
    AppLifecycleListener(onResume: () => unawaited(sync()));
    Supabase.instance.client.auth.onAuthStateChange.listen((s) {
      if (s.event == AuthChangeEvent.signedOut) {
        unawaited(
          NotificationService.clearShown().catchError(
            (Object e) => debugPrint('Clearing notifications failed: $e'),
          ),
        );
      }
      if (s.event != AuthChangeEvent.tokenRefreshed) unawaited(sync());
    }, onError: (_) {});
    unawaited(sync());
  }

  /// Returns false if the diary could not be read; alarms then stay as they
  /// were. Calls made during a run are answered by one more run after it.
  static Future<bool> sync() {
    _again = true;
    return _running ??= _run().whenComplete(() => _running = null);
  }

  static Future<bool> _run() async {
    var ok = true;
    var failures = 0;
    while (_again) {
      _again = false;
      try {
        await NotificationService.replaceAll(await load());
        ok = true;
        failures = 0;
      } catch (e) {
        debugPrint('Reminder sync failed: $e');
        ok = false;
        if (failures < retryDelays.length) {
          await Future<void>.delayed(retryDelays[failures++]);
          _again = true;
        }
      }
    }
    return ok;
  }

  static Future<List<UniversalReminder>> _loadFromDiary() async {
    final client = Supabase.instance.client;
    final uid = client.auth.currentUser?.id;
    if (uid == null || !NotificationSettings.enabled.value) return const [];

    final now = DateTime.now().toUtc().toIso8601String();
    final res = await Future.wait([
      client
          .from('daily_logs')
          .select(
            'id,reminder_at,scheduled_at,amount_grams,unit,is_taken,is_consumed,'
            'supplement_id,recipe_id,ingredient_id,'
            'supplements(name),recipes(name),ingredients(name)',
          )
          .eq('user_id', uid)
          .gt('reminder_at', now)
          .order('reminder_at', ascending: true)
          .limit(1000),
      client
          .from('medication_logs')
          .select(
            'id,reminder_at,scheduled_at,dose_amount,unit_type,is_taken,'
            'medication_id,medications(name)',
          )
          .eq('user_id', uid)
          .gt('reminder_at', now)
          .order('reminder_at', ascending: true)
          .limit(1000),
    ]);
    // Signed out or switched user while loading: these are not theirs.
    if (client.auth.currentUser?.id != uid) return const [];

    final all = [
      for (final r in res[0]) reminderFromLog('daily_logs', r),
      for (final r in res[1]) reminderFromLog('medication_logs', r),
    ].nonNulls.toList()..sort((a, b) => a.whenLocal.compareTo(b.whenLocal));
    return all.take(_limit).toList(growable: false);
  }
}

/// The reminder for a diary row, or null when none is due: already taken or
/// eaten, or saved without a reminder.
UniversalReminder? reminderFromLog(String table, Map<String, dynamic> row) {
  String text(dynamic v) => (v ?? '').toString().trim();
  bool yes(dynamic v) =>
      v == true || v == 1 || const {'true', 't', '1'}.contains(text(v));
  String nameOf(String relation) {
    final joined = row[relation];
    return joined is Map ? text(joined['name']) : '';
  }

  final id = text(row['id']);
  final when = DateTime.tryParse(text(row['reminder_at']))?.toLocal();
  if (id.isEmpty || when == null) return null;

  final VitalityCalendarCategory category;
  final String type;
  String name;
  final num? amount;
  var unit = '';
  if (table == 'medication_logs') {
    if (yes(row['is_taken'])) return null;
    category = VitalityCalendarCategory.medications;
    type = 'medication';
    name = nameOf('medications');
    amount = row['dose_amount'] as num?;
    unit = text(row['unit_type']);
  } else if (text(row['supplement_id']).isNotEmpty) {
    if (yes(row['is_taken'])) return null;
    category = VitalityCalendarCategory.supplements;
    type = 'supplement';
    name = nameOf('supplements');
    amount = row['amount_grams'] as num?;
    unit = text(row['unit']);
  } else {
    // Older food rows have no value here and count as eaten.
    if (row['is_consumed'] == null || yes(row['is_consumed'])) return null;
    category = VitalityCalendarCategory.fuel;
    type = 'food';
    name = nameOf('recipes');
    if (name.isEmpty) name = nameOf('ingredients');
    amount = row['amount_grams'] as num?;
    // Amounts are stored in metric whatever unit they were typed in.
    unit = const {'ml', 'fl oz'}.contains(text(row['unit'])) ? 'ml' : 'g';
  }

  final slot =
      DateTime.tryParse(text(row['scheduled_at']))?.toLocal() ?? when;
  return UniversalReminder(
    key: '$table:$id',
    title: VitalityNotificationCopy.buildTitle(category),
    body: VitalityNotificationCopy.buildBody(
      category: category,
      itemName: name,
      amount: amount,
      unit: unit,
    ),
    whenLocal: when,
    payload: {
      'item_type': type,
      'item_id': id,
      'target_date': supabaseDateOnly(slot),
    },
    alarmItemName: name,
    alarmAmount: amount == null
        ? null
        : VitalityNotificationCopy.formatAmountForDisplay(amount),
    alarmUnit: unit,
  );
}

/// Where the reminder belongs after its entry moves from [oldSlot] to
/// [newSlot]: the same distance before (or after) it.
DateTime? movedReminder({
  required DateTime? reminder,
  required int? offsetMinutes,
  required DateTime? oldSlot,
  required DateTime newSlot,
}) {
  if (reminder == null) return null;
  final before = offsetMinutes != null
      ? Duration(minutes: offsetMinutes)
      : (oldSlot?.difference(reminder) ?? Duration.zero);
  return newSlot.subtract(before);
}
