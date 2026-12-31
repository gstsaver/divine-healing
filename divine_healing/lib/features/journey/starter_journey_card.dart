import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/journey_providers.dart';
import '../../providers/subscription_providers.dart';
import '../../theme.dart';
import '../paywall/open_paywall.dart';
import 'starter_journey.dart';

/// Home-screen card for the first-week journey.
class StarterJourneyCard extends ConsumerWidget {
  const StarterJourneyCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(starterJourneyProvider);
    return async.when(
      loading: () => const SizedBox.shrink(),
      error: (_, __) => const SizedBox.shrink(),
      data: (days) {
        if (days.isEmpty) return const SizedBox.shrink();
        final current = currentStarterDay(days);
        final done = days.where((d) => d.completed).length;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Container(
            key: const Key('starter-journey'),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(DHRadius.card),
              border:
                  Border.all(color: DHColors.sunlightGold.withValues(alpha: 0.45)),
              boxShadow: DHShadows.card,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Your 7-day starter journey',
                    style: DHTypography.heading(size: 18)),
                const SizedBox(height: 4),
                Text(
                  done == days.length
                      ? 'You finished the first week. Revisit any day below.'
                      : 'One short session a day. $done of ${days.length} done.',
                  style: DHTypography.body(size: 13, color: DHColors.secondary),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    for (final day in days) ...[
                      _DayDot(day: day),
                      if (day.day != days.last.day) const SizedBox(width: 6),
                    ],
                  ],
                ),
                if (current != null) ...[
                  const SizedBox(height: 14),
                  _TodayRow(day: current),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _DayDot extends StatelessWidget {
  const _DayDot({required this.day});

  final ResolvedStarterDay day;

  @override
  Widget build(BuildContext context) {
    final filled = day.completed;
    return Expanded(
      child: Column(
        children: [
          Container(
            height: 8,
            decoration: BoxDecoration(
              color: filled ? DHColors.forestGreen : DHColors.softSage,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${day.day}',
            style: DHTypography.caption(
              color: filled ? DHColors.forestGreen : DHColors.secondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _TodayRow extends ConsumerWidget {
  const _TodayRow({required this.day});

  final ResolvedStarterDay day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = day.session;
    final locked =
        !session.isPreview && !ref.watch(hasFullAccessProvider);
    return InkWell(
      key: const Key('starter-journey-today'),
      onTap: () {
        if (locked) {
          openPaywall(
            context,
            source: 'starter_journey',
            returnTo: '/content/${session.id}',
          );
          return;
        }
        context.push('/content/${session.id}?source=starter_journey');
      },
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: DHColors.sageMist,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(
              locked ? Icons.lock_outline : Icons.play_circle_outline,
              color: DHColors.forestGreen,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    day.completed
                        ? 'Day ${day.day} complete'
                        : 'Day ${day.day} · ${day.theme}',
                    style: DHTypography.caption(color: DHColors.forestGreen),
                  ),
                  Text(session.title, style: DHTypography.heading(size: 16)),
                  if (session.durationMinutes > 0)
                    Text(
                      '${session.durationMinutes} min',
                      style:
                          DHTypography.caption(color: DHColors.secondary),
                    ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: DHColors.forestGreen),
          ],
        ),
      ),
    );
  }
}
