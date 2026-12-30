import 'dart:convert';
import 'dart:ui';

import 'package:android_alarm_manager_plus/android_alarm_manager_plus.dart';
import 'package:bio_cyber_os/core/notifications/notification_service.dart';
import 'package:bio_cyber_os/core/notifications/reminder_sync.dart';
import 'package:bio_cyber_os/core/settings/locale_settings.dart';
import 'package:bio_cyber_os/core/settings/notification_settings.dart';
import 'package:bio_cyber_os/core/settings/profile_settings.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzdata;

const _channels = [
  'dexterous.com/flutter/local_notifications',
  'flutter.baseflow.com/permissions/methods',
];

void main() {
  final messenger = TestWidgetsFlutterBinding.ensureInitialized()
      .defaultBinaryMessenger;

  /// Alarm id -> text and time, as the phone would hold them.
  final alarms = <int, Map<String, dynamic>>{};
  var scheduled = 0;

  setUpAll(() async {
    tzdata.initializeTimeZones();
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    SharedPreferences.setMockInitialValues({});
    messenger.setMockMethodCallHandler(
      const MethodChannel(
        'dev.fluttercommunity.plus/android_alarm_manager',
        JSONMethodCodec(),
      ),
      (call) async {
        final args = call.arguments as List;
        if (call.method == 'Alarm.oneShotAt') {
          scheduled++;
          final params = args.last;
          alarms[args.first as int] =
              (params is String ? jsonDecode(params) : params)
                  as Map<String, dynamic>;
        }
        if (call.method == 'Alarm.cancel') alarms.remove(args.first);
        return true;
      },
    );
    for (final name in _channels) {
      messenger.setMockMethodCallHandler(
        MethodChannel(name),
        (call) async => call.method == 'checkPermissionStatus' ? 1 : true,
      );
    }
    AndroidAlarmManager.setTestOverrides(
      getCallbackHandle: (_) => CallbackHandle.fromRawHandle(1),
    );
    ReminderSync.retryDelays = const [Duration.zero];
    await NotificationSettings.setEnabled(true);
  });

  UniversalReminder reminder(String id, {String body = 'x', int hours = 2}) =>
      UniversalReminder(
        key: 'medication_logs:$id',
        title: 't',
        body: body,
        whenLocal: DateTime(2100, 1, 1, hours),
      );
  List<String> bodies() => [for (final a in alarms.values) '${a['body']}'];

  test('alarms follow the diary: added, moved, removed', () async {
    var diary = [reminder('a', body: '1 mg'), reminder('b', body: 'b')];
    ReminderSync.load = () async => diary;
    expect(await ReminderSync.sync(), isTrue);
    expect(bodies(), unorderedEquals(['1 mg', 'b']));

    diary = [reminder('a', body: '2 mg', hours: 5)];
    await ReminderSync.sync();
    expect(bodies(), ['2 mg']);
    expect(
      alarms.values.single['when_ms'],
      DateTime(2100, 1, 1, 5).millisecondsSinceEpoch,
    );

    final before = scheduled;
    await ReminderSync.sync();
    expect(scheduled, before, reason: 'unchanged alarms are left alone');
  });

  test('switching notifications off removes alarms, on restores them', () async {
    ReminderSync.load = () async => [reminder('a')];
    await ReminderSync.sync();
    expect(alarms, hasLength(1));
    await NotificationSettings.setEnabled(false);
    await ReminderSync.sync();
    expect(alarms, isEmpty);
    await NotificationSettings.setEnabled(true);
    await ReminderSync.sync();
    expect(alarms, hasLength(1));
  });

  test('an unreadable diary keeps the alarms and is tried again', () async {
    ReminderSync.load = () async => [reminder('a')];
    await ReminderSync.sync();
    var calls = 0;
    ReminderSync.load = () async {
      calls++;
      throw Exception('offline');
    };
    expect(await ReminderSync.sync(), isFalse);
    expect(calls, 2);
    expect(alarms, hasLength(1));
  });

  test('a change made during a sync is not lost', () async {
    var diary = [reminder('a')];
    ReminderSync.load = () async {
      final snapshot = diary;
      await Future<void>.delayed(const Duration(milliseconds: 5));
      return snapshot;
    };
    final first = ReminderSync.sync();
    diary = const [];
    await Future.wait([first, ReminderSync.sync()]);
    expect(alarms, isEmpty);
  });

  group('diary rows', () {
    final at = DateTime(2100, 1, 1, 7, 30).toUtc().toIso8601String();
    final med = {
      'id': '1',
      'reminder_at': at,
      'dose_amount': 2,
      'unit_type': 'mg',
      'is_taken': false,
      'medications': {'name': 'Аналгин'},
    };

    test('a medication reminder carries its name and dose', () {
      final r = reminderFromLog('medication_logs', med)!;
      expect(r.key, 'medication_logs:1');
      expect(r.body, contains('Аналгин - 2 mg'));
      expect(r.whenLocal, DateTime(2100, 1, 1, 7, 30));
    });

    test('taken doses and eaten food have none', () {
      expect(
        reminderFromLog('medication_logs', {...med, 'is_taken': true}),
        isNull,
      );
      final food = {
        'id': '2',
        'reminder_at': at,
        'amount_grams': 28.0,
        'unit': 'oz',
        'recipes': {'name': 'Супа'},
      };
      expect(reminderFromLog('daily_logs', food), isNull);
      expect(
        reminderFromLog('daily_logs', {...food, 'is_consumed': true}),
        isNull,
      );
      final planned = reminderFromLog('daily_logs', {
        ...food,
        'is_consumed': false,
      })!;
      expect(planned.body, contains('Супа - 28 g'));
    });

    test('a moved dose moves its reminder, also across midnight', () {
      expect(
        movedReminder(
          reminder: DateTime(2100, 1, 2, 7, 30),
          offsetMinutes: 30,
          oldSlot: DateTime(2100, 1, 2, 8),
          newSlot: DateTime(2100, 1, 2, 0, 10),
        ),
        DateTime(2100, 1, 1, 23, 40),
      );
      expect(
        movedReminder(
          reminder: null,
          offsetMinutes: null,
          oldSlot: null,
          newSlot: DateTime(2100),
        ),
        isNull,
      );
    });
  });

  group('settings', () {
    test('a value never chosen in the profile keeps the phone setting', () async {
      SharedPreferences.setMockInitialValues({});
      await NotificationSettings.applyRemote(true);
      await NotificationSettings.applyRemote(null);
      expect(NotificationSettings.enabled.value, isTrue);
      await NotificationSettings.applyRemote(false);
      expect(NotificationSettings.enabled.value, isFalse);
    });

    test('a language that was not uploaded survives a profile load', () async {
      SharedPreferences.setMockInitialValues({});
      await LocaleSettings.choose(AppLanguagePreference.bulgarian);
      await LocaleSettings.applyRemote('en');
      expect(LocaleSettings.preference, AppLanguagePreference.bulgarian);
      await LocaleSettings.load();
      expect(LocaleSettings.preference, AppLanguagePreference.bulgarian);
    });

    test('"system" stays chosen after a restart', () async {
      SharedPreferences.setMockInitialValues({'selected_language': 'en'});
      await LocaleSettings.applyRemote('');
      await LocaleSettings.load();
      await ProfileSettings.loadLocal();
      expect(LocaleSettings.preference, AppLanguagePreference.system);
    });

    test('signing out forgets the measurements', () async {
      SharedPreferences.setMockInitialValues({});
      await ProfileSettings.setLocal(heightCm: 180, weightKg: 80, age: 40);
      await ProfileSettings.clear();
      expect(ProfileSettings.heightCm.value, isNull);
      expect(ProfileSettings.age.value, isNull);
      final p = await SharedPreferences.getInstance();
      expect(p.getString('profile_weight_kg'), isEmpty);
    });
  });
}
