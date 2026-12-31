import '../../models/content_session.dart';

/// One suggested day of the first-week journey.
///
/// [titles] are matched against the live catalogue, ignoring case and
/// surrounding space, so a renamed session still lands if the new title is
/// listed. [fallbackId] is the bundled `sh_content` id, used only when no
/// title matches.
class StarterDay {
  const StarterDay({
    required this.day,
    required this.theme,
    required this.titles,
    required this.fallbackId,
  });

  final int day;
  final String theme;
  final List<String> titles;
  final int fallbackId;
}

/// A day resolved against the catalogue the app actually loaded.
class ResolvedStarterDay {
  const ResolvedStarterDay({
    required this.spec,
    required this.theme,
    required this.session,
    required this.completed,
  });

  final StarterDay spec;
  final String theme;
  final ContentSession session;
  final bool completed;

  int get day => spec.day;
}

/// The seven sessions suggested for a new install.
///
/// Days 1 and 2 are the free audio previews, so someone who has not started
/// a trial can still finish the opening of the journey. Days 3–7 use short
/// sessions already in the library. Matching is by title first, because the
/// client edits content in Supabase and a hard-coded id would go stale.
const starterJourney = <StarterDay>[
  StarterDay(
    day: 1,
    theme: 'Ease in',
    titles: ['Anxiety Release Short'],
    fallbackId: 26,
  ),
  StarterDay(
    day: 2,
    theme: 'Settle anxiety',
    titles: ['Anxiety Release'],
    fallbackId: 15,
  ),
  StarterDay(
    day: 3,
    theme: 'Ground yourself',
    titles: ['Grounding', 'Grounding '],
    fallbackId: 30,
  ),
  StarterDay(
    day: 4,
    theme: 'Reset your breath',
    titles: ['Breath Reset'],
    fallbackId: 29,
  ),
  StarterDay(
    day: 5,
    theme: 'Start the morning',
    titles: ['Morning Meditation'],
    fallbackId: 17,
  ),
  StarterDay(
    day: 6,
    theme: 'Open the heart',
    titles: ['Heart Healing'],
    fallbackId: 13,
  ),
  StarterDay(
    day: 7,
    theme: 'Close the week',
    titles: ['Evening Calm'],
    fallbackId: 27,
  ),
];

String _norm(String value) => value.trim().toLowerCase();

/// The catalogue row for [day], or null when that session is gone.
ContentSession? sessionForDay(StarterDay day, List<ContentSession> sessions) {
  final wanted = day.titles.map(_norm).toSet();
  for (final session in sessions) {
    if (wanted.contains(_norm(session.title))) return session;
  }
  for (final session in sessions) {
    if (session.id == day.fallbackId) return session;
  }
  return null;
}

/// Days that still have a session in [sessions], with [completed] applied.
List<ResolvedStarterDay> resolveStarterJourney({
  required List<ContentSession> sessions,
  required Set<int> completedDays,
}) {
  final resolved = <ResolvedStarterDay>[];
  for (final day in starterJourney) {
    final session = sessionForDay(day, sessions);
    if (session == null) continue;
    resolved.add(
      ResolvedStarterDay(
        spec: day,
        theme: day.theme,
        session: session,
        completed: completedDays.contains(day.day),
      ),
    );
  }
  return resolved;
}

/// The first unfinished day, or the last day once the week is done.
ResolvedStarterDay? currentStarterDay(List<ResolvedStarterDay> days) {
  if (days.isEmpty) return null;
  for (final day in days) {
    if (!day.completed) return day;
  }
  return days.last;
}

/// Which journey day [session] belongs to, if any.
int? starterDayForSession(
  ContentSession session,
  List<ContentSession> catalogue,
) {
  for (final day in starterJourney) {
    final match = sessionForDay(day, catalogue);
    if (match != null && match.id == session.id) return day.day;
  }
  return null;
}
