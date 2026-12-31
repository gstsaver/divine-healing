import 'package:divine_healing/services/reminder_schedule.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final ends = DateTime.utc(2026, 1, 10, 12);

  test('prefers 36 hours before the trial ends', () {
    final now = DateTime.utc(2026, 1, 8, 12);
    expect(
      ReminderSchedule.trialReminderAt(ends, now: now),
      DateTime.utc(2026, 1, 9, 0),
    );
  });

  test('falls back to 24 hours before when 36 hours has already passed', () {
    final now = DateTime.utc(2026, 1, 9, 6);
    expect(
      ReminderSchedule.trialReminderAt(ends, now: now),
      DateTime.utc(2026, 1, 9, 12),
    );
  });

  test('does not schedule inside the last 24 hours', () {
    final now = DateTime.utc(2026, 1, 9, 18);
    expect(ReminderSchedule.trialReminderAt(ends, now: now), isNull);
  });

  test('does not schedule after the trial has ended', () {
    final now = DateTime.utc(2026, 1, 10, 13);
    expect(ReminderSchedule.trialReminderAt(ends, now: now), isNull);
  });

  test('the daily reminder starts tomorrow if 8 pm has already passed', () {
    final now = DateTime(2026, 1, 8, 21, 0);
    expect(
      ReminderSchedule.nextDailyAt(hour: 20, minute: 0, now: now),
      DateTime(2026, 1, 9, 20, 0),
    );
  });

  test('trial copy names the store and says cancelling avoids a charge', () {
    final body = ReminderSchedule.trialBody(storeName: 'Google Play');
    expect(body, contains('Google Play'));
    expect(body, contains('Cancel anytime'));
    expect(body, contains('will not be charged'));
  });
}
