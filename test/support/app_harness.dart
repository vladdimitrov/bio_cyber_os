import 'dart:ui' show CallbackHandle;

import 'package:android_alarm_manager_plus/android_alarm_manager_plus.dart';
import 'package:bio_cyber_os/core/notifications/reminder_sync.dart';
import 'package:bio_cyber_os/core/settings/locale_settings.dart';
import 'package:bio_cyber_os/core/settings/notification_settings.dart';
import 'package:bio_cyber_os/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import 'fake_supabase.dart';

/// Runs the whole app against [FakeSupabase].
class AppHarness {
  static final db = FakeSupabase();
  static const alice = 'alice@example.com';
  static const bob = 'bob@example.com';

  /// Alarm ids the phone holds.
  static final alarms = <int>{};

  static Future<void> setUpAll() async {
    final messenger =
        TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
    // The default test font is far wider than what a phone shows.
    for (final family in const ['Roboto', 'monospace']) {
      await (FontLoader(family)
            ..addFont(rootBundle.load('assets/fonts/Roboto-Regular.ttf'))
            ..addFont(rootBundle.load('assets/fonts/Roboto-Bold.ttf')))
          .load();
    }
    tzdata.initializeTimeZones();
    await initializeDateFormatting();
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    SharedPreferences.setMockInitialValues({});
    messenger.setMockMethodCallHandler(
      const MethodChannel(
        'dev.fluttercommunity.plus/android_alarm_manager',
        JSONMethodCodec(),
      ),
      (call) async {
        final args = call.arguments as List?;
        if (call.method == 'Alarm.oneShotAt') alarms.add(args!.first as int);
        if (call.method == 'Alarm.cancel') alarms.remove(args!.first);
        return true;
      },
    );
    for (final name in const [
      'dexterous.com/flutter/local_notifications',
      'flutter.baseflow.com/permissions/methods',
      'plugins.flutter.io/local_auth',
    ]) {
      messenger.setMockMethodCallHandler(
        MethodChannel(name),
        (call) async => call.method == 'checkPermissionStatus' ? 1 : true,
      );
    }
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => call.method == 'readAll' ? <String, String>{} : null,
    );
    AndroidAlarmManager.setTestOverrides(
      getCallbackHandle: (_) => CallbackHandle.fromRawHandle(1),
    );
    ReminderSync.retryDelays = const [Duration.zero];
    await Supabase.initialize(
      url: 'http://fake.test',
      anonKey: 'anon',
      debug: false,
      httpClient: db.client,
      authOptions: const FlutterAuthClientOptions(
        localStorage: EmptyLocalStorage(),
        detectSessionInUri: false,
        autoRefreshToken: false,
      ),
    );
    await NotificationSettings.setEnabled(true);
  }

  static String get uid => Supabase.instance.client.auth.currentUser!.id;

  static Future<void> start(
    WidgetTester tester, {
    String email = alice,
    Locale? locale = const Locale('en'),
    Size size = const Size(412, 915),
    double textScale = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    LocaleSettings.locale.value = locale;
    await Supabase.instance.client.auth.signInWithPassword(
      email: email,
      password: FakeSupabase.password,
    );
    await tester.pumpWidget(BioCyberOSApp(key: UniqueKey()));
    await settle(tester);
  }

  /// Like pumpAndSettle, but bounded: some screens keep animating.
  static Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  static String visible(WidgetTester tester) => {
    for (final e in find.byType(Text).evaluate())
      (e.widget as Text).data ?? '',
    for (final e in find.byType(TextField).evaluate())
      '[${(e.widget as TextField).decoration?.labelText}]',
    for (final e in find.byType(Tooltip).evaluate())
      '<${(e.widget as Tooltip).message}>',
  }.join(' | ');

  static Future<void> tap(WidgetTester tester, Finder f) async {
    var found = false;
    try {
      found = f.evaluate().isNotEmpty;
    } on StateError catch (_) {}
    if (!found) fail('Not on screen: ${f.describeMatch(Plurality.one)}. There is: ${visible(tester)}'.replaceAll('\n', ' '));
    await tester.ensureVisible(f);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(f);
    await settle(tester);
  }

  static Future<void> stop(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  }
}
