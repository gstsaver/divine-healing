import 'package:shared_preferences/shared_preferences.dart';

import 'reminder_schedule.dart';

/// Local reminder and starter-journey preferences.
///
/// These stay on the device. A daily reminder is a local notification, not
/// a server push, so there is nothing to sync and nothing to send.
class ReminderStore {
  ReminderStore._();

  static const _dailyAskedKey = 'dh_daily_reminder_asked';
  static const _dailyEnabledKey = 'dh_daily_reminder_enabled';
  static const _dailyHourKey = 'dh_daily_reminder_hour';
  static const _dailyMinuteKey = 'dh_daily_reminder_minute';
  static const _trialAskedKey = 'dh_trial_reminder_asked';
  static const _trialEnabledKey = 'dh_trial_reminder_enabled';
  static const _sessionsKey = 'dh_any_completions';
  static const _journeyKey = 'dh_journey_completed';

  static Future<SharedPreferences?> _prefs() async {
    try {
      return await SharedPreferences.getInstance();
    } catch (_) {
      return null;
    }
  }

  /// True after the first completed session on this install, so the daily
  /// reminder is not asked on a cold first launch.
  static Future<bool> noteAnyCompletion() async {
    final prefs = await _prefs();
    if (prefs == null) return false;
    final next = (prefs.getInt(_sessionsKey) ?? 0) + 1;
    await prefs.setInt(_sessionsKey, next);
    return next == 1;
  }

  static Future<bool> dailyAsked() async {
    final prefs = await _prefs();
    return prefs?.getBool(_dailyAskedKey) ?? false;
  }

  static Future<void> markDailyAsked() async {
    final prefs = await _prefs();
    await prefs?.setBool(_dailyAskedKey, true);
  }

  static Future<bool> dailyEnabled() async {
    final prefs = await _prefs();
    return prefs?.getBool(_dailyEnabledKey) ?? false;
  }

  static Future<int> dailyHour() async {
    final prefs = await _prefs();
    return prefs?.getInt(_dailyHourKey) ?? ReminderSchedule.defaultHour;
  }

  static Future<int> dailyMinute() async {
    final prefs = await _prefs();
    return prefs?.getInt(_dailyMinuteKey) ?? ReminderSchedule.defaultMinute;
  }

  static Future<void> setDaily({
    required bool enabled,
    int? hour,
    int? minute,
  }) async {
    final prefs = await _prefs();
    if (prefs == null) return;
    await prefs.setBool(_dailyEnabledKey, enabled);
    if (hour != null) await prefs.setInt(_dailyHourKey, hour);
    if (minute != null) await prefs.setInt(_dailyMinuteKey, minute);
  }

  static Future<bool> trialAsked() async {
    final prefs = await _prefs();
    return prefs?.getBool(_trialAskedKey) ?? false;
  }

  static Future<void> markTrialAsked() async {
    final prefs = await _prefs();
    await prefs?.setBool(_trialAskedKey, true);
  }

  static Future<bool> trialEnabled() async {
    final prefs = await _prefs();
    return prefs?.getBool(_trialEnabledKey) ?? false;
  }

  static Future<void> setTrialEnabled(bool enabled) async {
    final prefs = await _prefs();
    await prefs?.setBool(_trialEnabledKey, enabled);
  }

  static Future<Set<int>> completedJourneyDays() async {
    final prefs = await _prefs();
    final raw = prefs?.getString(_journeyKey);
    if (raw == null || raw.isEmpty) return <int>{};
    return raw
        .split(',')
        .map(int.tryParse)
        .whereType<int>()
        .where((day) => day >= 1 && day <= 7)
        .toSet();
  }

  /// Records [day] as done. True when this is the first time that day was
  /// completed, so analytics fire once.
  static Future<bool> completeJourneyDay(int day) async {
    if (day < 1 || day > 7) return false;
    final prefs = await _prefs();
    if (prefs == null) return false;
    final done = await completedJourneyDays();
    if (!done.add(day)) return false;
    final encoded = (done.toList()..sort()).join(',');
    await prefs.setString(_journeyKey, encoded);
    return true;
  }
}
