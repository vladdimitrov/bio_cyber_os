import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'dart:convert';
import 'package:android_alarm_manager_plus/android_alarm_manager_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import 'in_app_reminder_dispatcher.dart';
import '../settings/notification_settings.dart';
import 'web_notification_permissions_stub.dart'
    if (dart.library.html) 'web_notification_permissions_web.dart';

/// Parameters for [NotificationService.scheduleUniversal].
class UniversalReminder {
  const UniversalReminder({
    required this.key,
    required this.title,
    required this.body,
    required this.whenLocal,
    this.payload,
    this.alarmItemName,
    this.alarmAmount,
    this.alarmUnit,
  });

  final String key;
  final String title;
  final String body;
  final DateTime whenLocal;
  final Map<String, dynamic>? payload;

  /// Serialized for [AndroidAlarmManager] isolate + SharedPreferences backup.
  final String? alarmItemName;
  final String? alarmAmount;
  final String? alarmUnit;
}

@pragma('vm:entry-point')
class NotificationService {
  NotificationService._();

  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  static bool _inited = false;

  /// New channel id — Android will not upgrade an existing channel's importance.
  static const String _androidChannelId = 'vitality_system_alerts';
  static const String _androidChannelName = 'Vitality System Alerts';
  static const String _androidChannelDesc =
      'Critical reminders for health protocols';

  static const AndroidNotificationDetails _androidReminderDetails =
      AndroidNotificationDetails(
    _androidChannelId,
    _androidChannelName,
    channelDescription: _androidChannelDesc,
    importance: Importance.max,
    priority: Priority.max,
    fullScreenIntent: true,
    category: AndroidNotificationCategory.alarm,
    visibility: NotificationVisibility.public,
    playSound: true,
    enableVibration: true,
    audioAttributesUsage: AudioAttributesUsage.alarm,
  );

  static const DarwinNotificationDetails _darwinDetails =
      DarwinNotificationDetails();

  static const NotificationDetails _reminderDetails = NotificationDetails(
    android: _androidReminderDetails,
    iOS: _darwinDetails,
    macOS: _darwinDetails,
  );

  static const _alarmPayloadPrefix = 'vitality_os_alarm_payload_';
  static String _alarmPayloadKey(int id) => '$_alarmPayloadPrefix$id';
  static String _lastNotifyKey(int id) => 'vitality_os_last_notify_$id';

  /// Text for the alarm isolate. Its presence also marks the alarm as set, so
  /// [replaceAll] knows which ones exist.
  static String _alarmPayload(UniversalReminder r) {
    final itemName = r.alarmItemName ?? '';
    final amount = r.alarmAmount ?? '';
    final unit = r.alarmUnit ?? '';
    return jsonEncode({
      'title': r.title,
      'body': r.body,
      if (itemName.isNotEmpty) 'item_name': itemName,
      if (amount.isNotEmpty) 'amount': amount,
      if (unit.isNotEmpty) 'unit': unit,
      if (r.payload != null) 'payload': jsonEncode(r.payload),
      'when_ms': r.whenLocal.millisecondsSinceEpoch,
    });
  }

  static String? _stringFromDynamic(dynamic v) {
    if (v == null) return null;
    if (v is String) return v;
    return v.toString();
  }

  static String _bodyFromAlarmParts(
    String? itemName,
    String? amount,
    String? unit,
  ) {
    final name = (itemName ?? '').trim();
    final a = (amount ?? '').trim();
    final u = (unit ?? '').trim();
    if (name.isEmpty) return '';
    if (a.isEmpty && u.isEmpty) return name;
    if (u.isEmpty) return '$name - $a';
    return '$name - $a $u';
  }

  /// True if this [id] was shown from our code paths within the last 2 seconds.
  static Future<bool> _recentlyNotifiedSameId(int id) async {
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now().millisecondsSinceEpoch;
    final last =
        int.tryParse(prefs.getString(_lastNotifyKey(id)) ?? '') ?? 0;
    return last > 0 && now - last < 2000;
  }

  static Future<void> _markNotified(int id) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _lastNotifyKey(id),
      '${DateTime.now().millisecondsSinceEpoch}',
    );
  }

  /// A reminder this late (e.g. the phone was off) is not shown: prompting for
  /// a dose long after its time could lead to taking it twice. Same limit the
  /// reports use to count a dose as missed.
  static const Duration maxReminderDelay = Duration(minutes: 60);

  @visibleForTesting
  static bool isReminderStale(dynamic whenMs, DateTime now) =>
      whenMs is int &&
      now.millisecondsSinceEpoch - whenMs > maxReminderDelay.inMilliseconds;

  @pragma('vm:entry-point')
  static Future<void> _alarmManagerFire(
    int id,
    Map<String, dynamic> params,
  ) async {
    WidgetsFlutterBinding.ensureInitialized();

    // The plugin keeps one-shot alarms in its reboot list after they fire and
    // would replay them on every restart, so drop this one now.
    try {
      await AndroidAlarmManager.cancel(id);
    } catch (e) {
      debugPrint('Clearing fired alarm failed: $e');
    }
    if (isReminderStale(params['when_ms'], DateTime.now())) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_alarmPayloadKey(id));
      return;
    }

    // Called from AndroidAlarmManager background isolate.
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const settings = InitializationSettings(android: androidInit);
    final plugin = FlutterLocalNotificationsPlugin();
    await plugin.initialize(settings);

    if (await _recentlyNotifiedSameId(id)) {
      debugPrint('🛠️ REMINDER_CHECK: Dedupe skip AlarmManager id=$id');
      return;
    }

    try {
      await plugin.cancel(id);
    } catch (_) {}

    final prefs = await SharedPreferences.getInstance();
    var title = _stringFromDynamic(params['title'])?.trim() ?? '';
    var body = _stringFromDynamic(params['body']) ?? '';

    String? itemName = _stringFromDynamic(params['item_name']);
    String? amount = _stringFromDynamic(params['amount']);
    String? unit = _stringFromDynamic(params['unit']);

    final raw = prefs.getString(_alarmPayloadKey(id));
    if (raw != null && raw.isNotEmpty) {
      try {
        final map = jsonDecode(raw) as Map<String, dynamic>;
        if (title.isEmpty) {
          final t = _stringFromDynamic(map['title'])?.trim();
          if (t != null && t.isNotEmpty) title = t;
        }
        if (body.isEmpty) {
          final b = _stringFromDynamic(map['body']);
          if (b != null) body = b;
        }
        itemName ??= _stringFromDynamic(map['item_name']);
        amount ??= _stringFromDynamic(map['amount']);
        unit ??= _stringFromDynamic(map['unit']);
      } catch (_) {}
    }

    if (body.isEmpty) {
      body = _bodyFromAlarmParts(itemName, amount, unit);
    }
    if (title.isEmpty) {
      title = 'Vitality Calendar';
    }

    debugPrint('🛠️ REMINDER_CHECK: AlarmManager FIRE id=$id');
    await plugin.show(
      id,
      title,
      body,
      _reminderDetails,
    );
    await _markNotified(id);
    try {
      await prefs.remove(_alarmPayloadKey(id));
    } catch (_) {}
  }

  static bool get _nativeSupported {
    if (kIsWeb) return false;
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
  }

  /// Stable, non-cryptographic -> 31-bit positive int.
  static int hashId(String s) {
    var h = 0;
    for (final cu in s.codeUnits) {
      h = 0x1fffffff & (h * 31 + cu);
    }
    return h & 0x7fffffff;
  }

  static Future<void> init() async {
    if (_inited) return;
    _inited = true;

    await NotificationSettings.load();

    if (!_nativeSupported) {
      InAppReminderDispatcher.init();
      return;
    }

    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const darwinInit = DarwinInitializationSettings();
    const windowsInit = WindowsInitializationSettings(
      appName: 'BIO_CYBER OS',
      appUserModelId: 'com.biocyber.os',
      guid: '2b8a8c3e-7d7b-4af2-9fd8-9a7a46b3f3e1',
    );
    const linuxInit = LinuxInitializationSettings(
      defaultActionName: 'Open',
    );

    const settings = InitializationSettings(
      android: androidInit,
      iOS: darwinInit,
      macOS: darwinInit,
      windows: windowsInit,
      linux: linuxInit,
    );

    await _plugin.initialize(
      settings,
      onDidReceiveNotificationResponse: (resp) {
        debugPrint(
          'DEBUG: onDidReceiveNotificationResponse actionId=${resp.actionId} '
          'payload=${resp.payload} input=${resp.input}',
        );
      },
    );

    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await android?.createNotificationChannel(
      const AndroidNotificationChannel(
        _androidChannelId,
        _androidChannelName,
        description: _androidChannelDesc,
        importance: Importance.max,
        playSound: true,
        enableVibration: true,
        audioAttributesUsage: AudioAttributesUsage.alarm,
      ),
    );
  }

  static Future<void> _promptExactAlarmSettings(BuildContext context) async {
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF050510),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
        title: const Text(
          'EXACT ALARMS OFF',
          style: TextStyle(
            color: Color(0xFF00F3FF),
            fontFamily: 'monospace',
            fontWeight: FontWeight.w800,
          ),
        ),
        content: const Text(
          'Reminders need exact alarms so they fire on time (especially on Pixel / Android 14+).\n\n'
          'Open system settings and allow “Alarms & reminders” (or “Schedule exact alarm”) for this app.',
          style: TextStyle(
            color: Color(0xFF00F3FF),
            fontFamily: 'monospace',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('NOT NOW'),
          ),
          TextButton(
            onPressed: () async {
              Navigator.of(ctx).pop();
              await openAppSettings();
            },
            child: const Text('OPEN SETTINGS'),
          ),
        ],
      ),
    );
  }

  /// Best-effort permission request. Returns true if notifications are enabled.
  static Future<bool> requestPermissionIfNeeded(BuildContext context) async {
    await init();

    if (kIsWeb) {
      final ok = await requestWebNotificationPermission();
      return ok;
    }

    if (!_nativeSupported) {
      return true;
    }

    bool? granted;

    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (android != null) {
      granted = await android.requestNotificationsPermission();

      try {
        await android.requestExactAlarmsPermission();
      } catch (_) {}

      try {
        var exactStatus = await Permission.scheduleExactAlarm.status;
        if (exactStatus.isDenied || exactStatus.isRestricted) {
          await Permission.scheduleExactAlarm.request();
          exactStatus = await Permission.scheduleExactAlarm.status;
        }
        if (context.mounted &&
            (exactStatus.isDenied || exactStatus.isRestricted)) {
          await _promptExactAlarmSettings(context);
        }
      } catch (_) {}

      try {
        await android.requestFullScreenIntentPermission();
      } catch (_) {}
    }

    final ios = _plugin.resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin>();
    if (ios != null) {
      granted = await ios.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      );
    }

    final mac = _plugin.resolvePlatformSpecificImplementation<
        MacOSFlutterLocalNotificationsPlugin>();
    if (mac != null) {
      granted = await mac.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      );
    }

    granted ??= true;

    if (granted != true && context.mounted) {
      await showDialog<void>(
        context: context,
        builder: (_) => AlertDialog(
          backgroundColor: const Color(0xFF050510),
          shape:
              const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
          title: const Text(
            'NOTIFICATIONS DISABLED',
            style: TextStyle(
              color: Color(0xFF00F3FF),
              fontFamily: 'monospace',
              fontWeight: FontWeight.w800,
            ),
          ),
          content: const Text(
            'Reminders help keep your protocol consistent.\n\n'
            'Please enable notifications in system settings to receive intake reminders.',
            style: TextStyle(
              color: Color(0xFF00F3FF),
              fontFamily: 'monospace',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    }

    return granted == true;
  }

  /// Asks for permission and switches notifications on in the app, so a
  /// reminder the user has just asked for is not dropped by the setting.
  static Future<bool> prepareForReminder(BuildContext context) async {
    final ok = await requestPermissionIfNeeded(context);
    if (ok && !NotificationSettings.enabled.value) {
      await NotificationSettings.setEnabled(true);
    }
    return ok;
  }

  /// Clears reminders already on the screen: they name what a person takes,
  /// so they must not stay after that person signs out.
  static Future<void> clearShown() async {
    await init();
    if (_nativeSupported) await _plugin.cancelAll();
  }

  static Future<void> cancelByKey(String key) async {
    await init();
    if (_nativeSupported) {
      await _cancelId(hashId(key));
    } else {
      await InAppReminderDispatcher.cancel(key);
    }
  }

  static Future<void> _cancelId(int id) async {
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        await AndroidAlarmManager.cancel(id);
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove(_alarmPayloadKey(id));
      } catch (e) {
        debugPrint('Cancelling alarm $id failed: $e');
      }
    }
    await _plugin.cancel(id);
  }

  /// Alarms confirmed since the app started. The system drops them on a force
  /// stop, so the saved text alone does not prove that an alarm still exists.
  static final Set<int> _confirmedAlarms = {};

  /// Makes [reminders] the only ones waiting; the rest are cancelled.
  static Future<void> replaceAll(List<UniversalReminder> reminders) async {
    await init();
    final wanted = NotificationSettings.enabled.value
        ? reminders
        : const <UniversalReminder>[];

    if (!_nativeSupported) {
      await InAppReminderDispatcher.cancelAll();
      for (final r in wanted) {
        await scheduleUniversal(r);
      }
      return;
    }

    final ids = {for (final r in wanted) hashId(r.key)};
    if (defaultTargetPlatform != TargetPlatform.android) {
      for (final p in await _plugin.pendingNotificationRequests()) {
        if (!ids.contains(p.id)) await _plugin.cancel(p.id);
      }
      for (final r in wanted) {
        await scheduleUniversal(r);
      }
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    // The alarm isolate removes entries behind this isolate's cache.
    await prefs.reload();
    for (final key in prefs.getKeys().toList()) {
      if (!key.startsWith(_alarmPayloadPrefix)) continue;
      final id = int.tryParse(key.substring(_alarmPayloadPrefix.length));
      if (id == null || ids.contains(id)) continue;
      _confirmedAlarms.remove(id);
      await _cancelId(id);
    }
    for (final r in wanted) {
      final id = hashId(r.key);
      final unchanged =
          _confirmedAlarms.contains(id) &&
          prefs.getString(_alarmPayloadKey(id)) == _alarmPayload(r);
      if (!unchanged) await scheduleUniversal(r);
    }
  }

  /// Android: [AndroidAlarmManager.oneShotAt] only, restored after a reboot.
  /// iOS: [zonedSchedule]. Desktop / web: in-app only.
  static Future<void> scheduleUniversal(UniversalReminder reminder) async {
    await init();

    if (!NotificationSettings.enabled.value) return;

    final targetLocal = reminder.whenLocal.isUtc
        ? reminder.whenLocal.toLocal()
        : reminder.whenLocal;
    final tzNow = tz.TZDateTime.now(tz.local);
    final scheduledDateTime = tz.TZDateTime.from(targetLocal, tz.local);
    if (!scheduledDateTime.isAfter(tzNow)) return;

    if (!_nativeSupported) {
      await InAppReminderDispatcher.schedule(
        key: reminder.key,
        title: reminder.title,
        body: reminder.body,
        whenLocal: targetLocal,
        payload: reminder.payload,
      );
      debugPrint(
        'DEBUG: In-app reminder scheduled for ${targetLocal.toIso8601String()} with content "${reminder.title}" | "${reminder.body}"',
      );
      return;
    }

    final id = hashId(reminder.key);
    final payloadStr =
        reminder.payload == null ? null : jsonEncode(reminder.payload);

    Future<void> scheduleAndroidAlarm() async {
      final alarmParams = <String, dynamic>{
        'title': reminder.title,
        'body': reminder.body,
        if (reminder.alarmItemName != null &&
            reminder.alarmItemName!.trim().isNotEmpty)
          'item_name': reminder.alarmItemName!.trim(),
        if (reminder.alarmAmount != null &&
            reminder.alarmAmount!.trim().isNotEmpty)
          'amount': reminder.alarmAmount!.trim(),
        if (reminder.alarmUnit != null && reminder.alarmUnit!.trim().isNotEmpty)
          'unit': reminder.alarmUnit!.trim(),
        'when_ms': scheduledDateTime.millisecondsSinceEpoch,
      };
      try {
        // The plugin silently drops exact alarms without this permission; a
        // slightly late reminder is better than none.
        final exact = await Permission.scheduleExactAlarm.isGranted;
        final ok = await AndroidAlarmManager.oneShotAt(
          scheduledDateTime,
          id,
          _alarmManagerFire,
          exact: exact,
          wakeup: true,
          allowWhileIdle: true,
          rescheduleOnReboot: true,
          params: alarmParams,
        );
        if (ok) _confirmedAlarms.add(id);
        debugPrint(
          'Reminder alarm id=$id at=$scheduledDateTime exact=$exact ok=$ok',
        );
      } catch (e) {
        debugPrint('🛠️ REMINDER_CHECK: AlarmManager oneShotAt failed: $e');
      }
    }

    if (defaultTargetPlatform == TargetPlatform.android) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_alarmPayloadKey(id), _alarmPayload(reminder));
      await scheduleAndroidAlarm();
      return;
    }

    try {
      await _plugin.zonedSchedule(
        id,
        reminder.title,
        reminder.body,
        scheduledDateTime,
        _reminderDetails,
        payload: payloadStr,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      );
    } catch (e) {
      debugPrint('Notification schedule failed: $e');
    }
  }

  static Future<void> scheduleByKey({
    required String key,
    required String title,
    required String body,
    required DateTime whenLocal,
    Map<String, dynamic>? payload,
    String? alarmItemName,
    String? alarmAmount,
    String? alarmUnit,
  }) =>
      scheduleUniversal(
        UniversalReminder(
          key: key,
          title: title,
          body: body,
          whenLocal: whenLocal,
          payload: payload,
          alarmItemName: alarmItemName,
          alarmAmount: alarmAmount,
          alarmUnit: alarmUnit,
        ),
      );

  static Future<void> scheduleTestIn5Seconds({
    required String key,
    required String title,
    required String body,
  }) async {
    await init();
    if (!NotificationSettings.enabled.value) return;
    if (!_nativeSupported) return;

    final now = tz.TZDateTime.now(tz.local);
    final scheduledDateTime = now.add(const Duration(seconds: 5));
    debugPrint('🔔 TZ.LOCAL: ${tz.local.name} offset=${now.timeZoneOffset}');
    debugPrint('🔔 ACTUAL LOCAL TIME: ${now.toString()}');
    debugPrint('🔔 ACTUAL TARGET TIME: ${scheduledDateTime.toString()}');

    await scheduleUniversal(
      UniversalReminder(
        key: key,
        title: title,
        body: body,
        whenLocal: scheduledDateTime,
      ),
    );
  }

  static Future<void> showDebugNow({
    required String key,
    required String title,
    required String body,
  }) async {
    await init();
    if (!NotificationSettings.enabled.value) return;
    if (!_nativeSupported) return;

    final id = hashId(key);
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    debugPrint(
      '🛠️ REMINDER_CHECK: showNow START tz.local=${tz.local.name} '
      'now=${tz.TZDateTime.now(tz.local)} notifEnabled=${await android?.areNotificationsEnabled()}',
    );

    if (defaultTargetPlatform == TargetPlatform.android) {
      if (await _recentlyNotifiedSameId(id)) {
        debugPrint('🛠️ REMINDER_CHECK: Dedupe skip showDebugNow id=$id');
        return;
      }
    }

    debugPrint(
      '🛠️ REMINDER_CHECK: showNow id=$id tz.local=${tz.local.name} now=${tz.TZDateTime.now(tz.local)}',
    );
    await _plugin.show(
      id,
      title,
      body,
      _reminderDetails,
    );
    if (defaultTargetPlatform == TargetPlatform.android) {
      await _markNotified(id);
    }
  }
}
