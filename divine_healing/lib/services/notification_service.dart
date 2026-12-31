import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'reminder_schedule.dart';
import 'reminder_store.dart';

/// Local notifications for the daily practice reminder and the trial-ending
/// reminder.
///
/// Nothing is requested on first launch. Permission is asked only after the
/// person opts in — after the first completed session for the daily
/// reminder, and after a trial starts for the trial reminder. Web is a
/// no-op: the plugin has no browser implementation we rely on.
class NotificationService {
  NotificationService._();

  static final instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _ready = false;

  static bool get isSupported {
    if (kIsWeb) return false;
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
  }

  Future<void> init() async {
    if (!isSupported || _ready) return;
    try {
      tzdata.initializeTimeZones();
      try {
        final name = await FlutterTimezone.getLocalTimezone();
        tz.setLocalLocation(tz.getLocation(name));
      } catch (_) {
        tz.setLocalLocation(tz.UTC);
      }

      const android = AndroidInitializationSettings('@mipmap/launcher_icon');
      const ios = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );
      await _plugin.initialize(
        const InitializationSettings(android: android, iOS: ios),
      );
      _ready = true;
      await rescheduleFromStore();
    } catch (_) {
      _ready = false;
    }
  }

  /// Asks the OS for notification permission. Called only after an opt-in.
  Future<bool> requestPermission() async {
    if (!isSupported) return false;
    await init();
    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        final android = _plugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
        final granted = await android?.requestNotificationsPermission();
        return granted ?? false;
      }
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        final ios = _plugin.resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin>();
        final granted = await ios?.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        );
        return granted ?? false;
      }
    } catch (_) {
      return false;
    }
    return false;
  }

  Future<bool> hasPermission() async {
    if (!isSupported) return false;
    await init();
    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        final android = _plugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
        return await android?.areNotificationsEnabled() ?? false;
      }
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        final ios = _plugin.resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin>();
        final status = await ios?.checkPermissions();
        return status?.isEnabled ?? false;
      }
    } catch (_) {
      return false;
    }
    return false;
  }

  /// Re-applies whatever the person last chose. Safe to call on every launch
  /// so a reboot or a timezone change does not silently drop the reminder.
  Future<void> rescheduleFromStore() async {
    if (!_ready) return;
    if (await ReminderStore.dailyEnabled()) {
      await scheduleDaily(
        hour: await ReminderStore.dailyHour(),
        minute: await ReminderStore.dailyMinute(),
      );
    } else {
      await cancelDaily();
    }
  }

  Future<void> scheduleDaily({required int hour, required int minute}) async {
    if (!_ready) return;
    try {
      await _plugin.cancel(ReminderSchedule.dailyNotificationId);
      final when = ReminderSchedule.nextDailyAt(hour: hour, minute: minute);
      await _plugin.zonedSchedule(
        ReminderSchedule.dailyNotificationId,
        ReminderSchedule.dailyTitle(),
        ReminderSchedule.dailyBody(),
        tz.TZDateTime.from(when, tz.local),
        NotificationDetails(
          android: AndroidNotificationDetails(
            ReminderSchedule.dailyChannelId,
            'Daily practice',
            channelDescription:
                'Optional reminder to sit with a session, at the time you chose.',
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
          ),
          iOS: const DarwinNotificationDetails(),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: DateTimeComponents.time,
      );
    } catch (_) {
      // A missed schedule must never break the session that just finished.
    }
  }

  Future<void> cancelDaily() async {
    if (!_ready) return;
    try {
      await _plugin.cancel(ReminderSchedule.dailyNotificationId);
    } catch (_) {}
  }

  /// One-shot reminder 24–48 hours before [trialEndsAt].
  Future<bool> scheduleTrialReminder({
    required DateTime trialEndsAt,
    required String storeName,
  }) async {
    if (!_ready) return false;
    final when = ReminderSchedule.trialReminderAt(trialEndsAt);
    if (when == null) return false;
    try {
      await _plugin.cancel(ReminderSchedule.trialNotificationId);
      await _plugin.zonedSchedule(
        ReminderSchedule.trialNotificationId,
        ReminderSchedule.trialTitle(),
        ReminderSchedule.trialBody(storeName: storeName),
        tz.TZDateTime.from(when, tz.local),
        NotificationDetails(
          android: AndroidNotificationDetails(
            ReminderSchedule.trialChannelId,
            'Trial reminders',
            channelDescription:
                'Optional reminder before a free trial ends, so you can cancel in the store if you want to.',
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
          ),
          iOS: const DarwinNotificationDetails(),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> cancelTrialReminder() async {
    if (!_ready) return;
    try {
      await _plugin.cancel(ReminderSchedule.trialNotificationId);
    } catch (_) {}
  }
}
