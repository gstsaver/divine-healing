import 'package:flutter/material.dart';

import '../../services/analytics_service.dart';
import '../../services/notification_service.dart';
import '../../services/reminder_schedule.dart';
import '../../services/reminder_store.dart';
import '../../theme.dart';

/// Profile controls for the optional daily reminder.
class ReminderSettings extends StatefulWidget {
  const ReminderSettings({super.key});

  @override
  State<ReminderSettings> createState() => _ReminderSettingsState();
}

class _ReminderSettingsState extends State<ReminderSettings> {
  bool _loaded = false;
  bool _enabled = false;
  int _hour = ReminderSchedule.defaultHour;
  int _minute = ReminderSchedule.defaultMinute;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final enabled = await ReminderStore.dailyEnabled();
    final hour = await ReminderStore.dailyHour();
    final minute = await ReminderStore.dailyMinute();
    if (!mounted) return;
    setState(() {
      _enabled = enabled;
      _hour = hour;
      _minute = minute;
      _loaded = true;
    });
  }

  Future<void> _toggle(bool value) async {
    if (!NotificationService.isSupported) return;
    if (value) {
      final granted = await NotificationService.instance.requestPermission();
      if (!granted) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Notifications are off. Allow them in system settings to get '
              'a daily reminder.',
            ),
          ),
        );
        return;
      }
      await ReminderStore.setDaily(
        enabled: true,
        hour: _hour,
        minute: _minute,
      );
      await ReminderStore.markDailyAsked();
      await NotificationService.instance.scheduleDaily(
        hour: _hour,
        minute: _minute,
      );
      AnalyticsService.instance.logReminderOptIn(kind: 'daily');
    } else {
      await ReminderStore.setDaily(enabled: false);
      await NotificationService.instance.cancelDaily();
    }
    if (mounted) setState(() => _enabled = value);
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _hour, minute: _minute),
    );
    if (picked == null) return;
    setState(() {
      _hour = picked.hour;
      _minute = picked.minute;
    });
    await ReminderStore.setDaily(
      enabled: _enabled,
      hour: _hour,
      minute: _minute,
    );
    if (_enabled) {
      await NotificationService.instance.scheduleDaily(
        hour: _hour,
        minute: _minute,
      );
    }
  }

  String get _timeLabel {
    final tod = TimeOfDay(hour: _hour, minute: _minute);
    return tod.format(context);
  }

  @override
  Widget build(BuildContext context) {
    if (!NotificationService.isSupported) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(DHRadius.card),
        border: Border.all(color: DHColors.sunlightGold.withValues(alpha: 0.25)),
      ),
      child: Column(
        children: [
          SwitchListTile(
            key: const Key('daily-reminder-toggle'),
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(Icons.notifications_outlined,
                color: DHColors.forestGreen),
            title: Text('Daily reminder', style: DHTypography.heading(size: 16)),
            subtitle: Text(
              _loaded
                  ? (_enabled
                      ? 'On, around $_timeLabel'
                      : 'Off. Asked after your first session.')
                  : 'Loading…',
              style: DHTypography.caption(color: DHColors.secondary),
            ),
            value: _enabled,
            onChanged: _loaded ? _toggle : null,
          ),
          if (_enabled)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const Key('daily-reminder-time'),
                onPressed: _pickTime,
                child: Text('Change time ($_timeLabel)'),
              ),
            ),
        ],
      ),
    );
  }
}
