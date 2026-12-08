import 'package:divine_healing/features/welcome/welcome_session.dart';
import 'package:divine_healing/models/content_session.dart';
import 'package:flutter_test/flutter_test.dart';

ContentSession _session({
  required int id,
  required String title,
  required bool preview,
  required String body,
  int minutes = 0,
  int sort = 0,
}) {
  return ContentSession(
    id: id,
    category: 'meditation',
    title: title,
    description: '',
    contentBody: body,
    durationMinutes: minutes,
    isPreview: preview,
    sortOrder: sort,
  );
}

void main() {
  test('the shortest audio preview is the welcome session', () {
    final picked = pickWelcomeSession([
      _session(
        id: 32,
        title: 'Introduction to Reiki',
        preview: true,
        body: '',
      ),
      _session(
        id: 15,
        title: 'Anxiety Release',
        preview: true,
        body: 'audio/15.mp3',
        minutes: 10,
      ),
      _session(
        id: 26,
        title: 'Anxiety Release Short',
        preview: true,
        body: 'audio/26.mp3',
        minutes: 5,
      ),
      _session(
        id: 1,
        title: 'Paid and shorter',
        preview: false,
        body: 'audio/1.mp3',
        minutes: 1,
      ),
    ]);

    expect(picked?.id, 26);
  });

  test('a text preview is used when nothing has audio', () {
    final picked = pickWelcomeSession([
      _session(
        id: 32,
        title: 'Introduction to Reiki',
        preview: true,
        body: '',
      ),
    ]);

    expect(picked?.id, 32);
  });

  test('an empty catalogue has no welcome session', () {
    expect(pickWelcomeSession(const []), isNull);
  });

  test('a queued welcome session is consumed once', () {
    WelcomeLaunch.queue(26);
    expect(WelcomeLaunch.take(), 26);
    expect(WelcomeLaunch.take(), isNull);
  });
}
