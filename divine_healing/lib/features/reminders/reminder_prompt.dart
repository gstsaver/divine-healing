import 'package:flutter/material.dart';

import '../../services/analytics_service.dart';
import '../../services/notification_service.dart';
import '../../services/reminder_schedule.dart';
import '../../services/reminder_store.dart';
import '../../theme.dart';

/// Asks once, after the first completed session, whether to send a daily
/// reminder. Permission is requested only if they say yes.
Future<void> maybeAskDailyReminder(BuildContext context) async {
  if (!NotificationService.isSupported) return;
  if (await ReminderStore.dailyAsked()) return;
  if (!context.mounted) return;

  final enable = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('A gentle daily reminder?'),
      content: const Text(
        'We can remind you once a day, around 8 pm, to sit with a session. '
        'You can change the time or turn this off in Profile. Nothing is '
        'sent unless you allow notifications.',
      ),
      actions: [
        TextButton(
          key: const Key('daily-reminder-decline'),
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('No thanks'),
        ),
        ElevatedButton(
          key: const Key('daily-reminder-accept'),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Remind me'),
        ),
      ],
    ),
  );
  await ReminderStore.markDailyAsked();
  if (enable != true) {
    await ReminderStore.setDaily(enabled: false);
    return;
  }

  final granted = await NotificationService.instance.requestPermission();
  if (!granted) {
    await ReminderStore.setDaily(enabled: false);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Notifications are off. You can turn them on in system settings, '
            'then enable the reminder in Profile.',
          ),
        ),
      );
    }
    return;
  }

  await ReminderStore.setDaily(
    enabled: true,
    hour: ReminderSchedule.defaultHour,
    minute: ReminderSchedule.defaultMinute,
  );
  await NotificationService.instance.scheduleDaily(
    hour: ReminderSchedule.defaultHour,
    minute: ReminderSchedule.defaultMinute,
  );
  AnalyticsService.instance.logReminderOptIn(kind: 'daily');
}

/// Asks once, after a free trial starts, whether to remind them before it
/// ends. Honest about cancellation and about the store that bills them.
Future<void> maybeAskTrialReminder(
  BuildContext context, {
  required DateTime? trialEndsAt,
  required String storeName,
}) async {
  if (!NotificationService.isSupported) return;
  if (await ReminderStore.trialAsked()) return;
  if (trialEndsAt == null) return;
  if (ReminderSchedule.trialReminderAt(trialEndsAt) == null) return;
  if (!context.mounted) return;

  final enable = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Remind you before the trial ends?'),
      content: Text(
        'We can send one reminder about a day and a half before your free '
        'trial ends. You keep the full library until then, and you can '
        'cancel anytime in $storeName. Nothing is sent unless you allow '
        'notifications.',
      ),
      actions: [
        TextButton(
          key: const Key('trial-reminder-decline'),
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(
            'No thanks',
            style: DHTypography.body(size: 14, color: DHColors.secondary),
          ),
        ),
        ElevatedButton(
          key: const Key('trial-reminder-accept'),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Remind me'),
        ),
      ],
    ),
  );
  await ReminderStore.markTrialAsked();
  if (enable != true) {
    await ReminderStore.setTrialEnabled(false);
    return;
  }

  final granted = await NotificationService.instance.requestPermission();
  if (!granted) {
    await ReminderStore.setTrialEnabled(false);
    return;
  }
  final scheduled = await NotificationService.instance.scheduleTrialReminder(
    trialEndsAt: trialEndsAt,
    storeName: storeName,
  );
  await ReminderStore.setTrialEnabled(scheduled);
  if (scheduled) {
    AnalyticsService.instance.logReminderOptIn(kind: 'trial');
  }
}
