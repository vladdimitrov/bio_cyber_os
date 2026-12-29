import 'package:bio_cyber_os/core/notifications/notification_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 5, 12, 12);
  int minutesAgo(int m) =>
      now.subtract(Duration(minutes: m)).millisecondsSinceEpoch;

  test('reminders are shown up to an hour late, then dropped', () {
    expect(NotificationService.isReminderStale(minutesAgo(0), now), isFalse);
    expect(NotificationService.isReminderStale(minutesAgo(59), now), isFalse);
    expect(NotificationService.isReminderStale(minutesAgo(61), now), isTrue);
  });

  test('alarms from older versions without a time are still shown', () {
    expect(NotificationService.isReminderStale(null, now), isFalse);
  });
}
