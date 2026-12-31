/// When a trial-ending reminder should fire, and the copy it carries.
///
/// The reminder is a local notification, so the time is computed on the
/// device from the trial end the store or `sh_subscribers` already knows.
/// Nothing here talks to a plugin, so the window can be tested without a
/// phone.
class ReminderSchedule {
  ReminderSchedule._();

  /// Preferred lead time: a day and a half before the trial ends, which
  /// sits in the 24–48 hour window the release asked for.
  static const preferredLead = Duration(hours: 36);

  /// Do not fire later than this before the end — less than a day is too
  /// late for someone who needs time to cancel in the store.
  static const minimumLead = Duration(hours: 24);

  /// Do not fire earlier than this before the end.
  static const maximumLead = Duration(hours: 48);

  static const dailyNotificationId = 1001;
  static const trialNotificationId = 1002;

  static const dailyChannelId = 'daily_practice';
  static const trialChannelId = 'trial_reminders';

  /// Default daily reminder: 8 pm local, as requested.
  static const defaultHour = 20;
  static const defaultMinute = 0;

  /// The instant to fire, or null when the trial is already inside the
  /// last 24 hours (too late to be useful) or the end is unknown.
  static DateTime? trialReminderAt(DateTime trialEndsAt, {DateTime? now}) {
    final clock = now ?? DateTime.now();
    if (!trialEndsAt.isAfter(clock)) return null;

    final preferred = trialEndsAt.subtract(preferredLead);
    if (preferred.isAfter(clock)) return preferred;

    final latest = trialEndsAt.subtract(minimumLead);
    if (latest.isAfter(clock)) return latest;

    return null;
  }

  /// Next occurrence of [hour]:[minute] in local time. If that moment has
  /// already passed today, the reminder starts tomorrow.
  static DateTime nextDailyAt({
    required int hour,
    required int minute,
    DateTime? now,
  }) {
    final clock = now ?? DateTime.now();
    var next = DateTime(clock.year, clock.month, clock.day, hour, minute);
    if (!next.isAfter(clock)) {
      next = next.add(const Duration(days: 1));
    }
    return next;
  }

  static String dailyTitle() => 'A few minutes for yourself';

  static String dailyBody() =>
      'Your Divine Awakening session is ready whenever you are.';

  /// Honest trial copy: names the remaining window, what they keep, and
  /// that cancelling is done in the store. No invented deadline.
  static String trialTitle() => 'Your free trial ends soon';

  static String trialBody({required String storeName}) =>
      'You still have the full library, including every guided session. '
      'Cancel anytime in $storeName before the trial ends and you will not '
      'be charged.';
}
