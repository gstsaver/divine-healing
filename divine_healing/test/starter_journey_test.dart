import 'package:divine_healing/features/journey/starter_journey.dart';
import 'package:divine_healing/models/content_session.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the first two days are the free audio previews', () {
    expect(starterJourney[0].titles, contains('Anxiety Release Short'));
    expect(starterJourney[1].titles, contains('Anxiety Release'));
  });

  test('days resolve by title, ignoring trailing space', () {
    final sessions = [
      _session(26, 'Anxiety Release Short', preview: true, minutes: 5),
      _session(15, 'Anxiety Release', preview: true, minutes: 10),
      _session(30, 'Grounding ', minutes: 8),
      _session(29, 'Breath Reset', minutes: 6),
      _session(17, 'Morning Meditation', minutes: 13),
      _session(13, 'Heart Healing', minutes: 12),
      _session(27, 'Evening Calm', minutes: 7),
    ];
    final days = resolveStarterJourney(
      sessions: sessions,
      completedDays: {1},
    );
    expect(days, hasLength(7));
    expect(days.first.completed, isTrue);
    expect(days[2].session.title.trim(), 'Grounding');
    expect(currentStarterDay(days)!.day, 2);
    expect(starterDayForSession(sessions[2], sessions), 3);
  });

  test('a missing session drops that day rather than inventing one', () {
    final days = resolveStarterJourney(
      sessions: [
        _session(26, 'Anxiety Release Short', preview: true, minutes: 5),
      ],
      completedDays: {},
    );
    expect(days, hasLength(1));
    expect(days.single.day, 1);
  });
}

ContentSession _session(
  int id,
  String title, {
  bool preview = false,
  int minutes = 10,
}) {
  return ContentSession(
    id: id,
    category: 'meditation',
    title: title,
    description: '',
    contentBody: 'audio/$id.mp3',
    durationMinutes: minutes,
    isPreview: preview,
    sortOrder: 0,
  );
}
