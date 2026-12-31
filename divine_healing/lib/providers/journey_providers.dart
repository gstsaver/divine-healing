import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/journey/starter_journey.dart';
import '../services/reminder_store.dart';
import 'content_providers.dart';

/// Completed starter-journey days, refreshed after a session finishes.
final journeyCompletedProvider = FutureProvider<Set<int>>((ref) {
  return ReminderStore.completedJourneyDays();
});

/// The seven suggested days resolved against the loaded catalogue.
final starterJourneyProvider =
    FutureProvider<List<ResolvedStarterDay>>((ref) async {
  final sessions = await ref.watch(allSessionsProvider(null).future);
  final completed = await ref.watch(journeyCompletedProvider.future);
  return resolveStarterJourney(sessions: sessions, completedDays: completed);
});
