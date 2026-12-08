import '../../models/content_session.dart';

/// The free preview the welcome step should open.
///
/// Prefers the shortest session that actually has audio, so the first tap
/// starts something they can hear. Introduction to Reiki is a free preview
/// and has no audio file; opening that would look like a broken play button.
/// A list with no audio preview falls back to whatever preview there is.
ContentSession? pickWelcomeSession(List<ContentSession> sessions) {
  final previews = sessions.where((s) => s.isPreview).toList();
  final pool = previews.isNotEmpty ? previews : sessions;
  if (pool.isEmpty) return null;
  final withAudio = pool.where((s) => s.hasAudio).toList();
  final candidates = withAudio.isNotEmpty ? withAudio : pool;
  final ranked = [...candidates]..sort((a, b) {
      final byDuration = _rank(a).compareTo(_rank(b));
      if (byDuration != 0) return byDuration;
      return a.sortOrder.compareTo(b.sortOrder);
    });
  return ranked.first;
}

int _rank(ContentSession session) =>
    session.durationMinutes <= 0 ? 1 << 20 : session.durationMinutes;

/// Set by the welcome step and consumed once by the home shell, so the shell
/// is mounted underneath the session that is about to play.
class WelcomeLaunch {
  WelcomeLaunch._();

  static int? _contentId;

  static void queue(int contentId) => _contentId = contentId;

  static int? take() {
    final id = _contentId;
    _contentId = null;
    return id;
  }
}
