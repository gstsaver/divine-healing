import 'package:shared_preferences/shared_preferences.dart';

/// How many times this install has been cold-started, whether the welcome
/// step has been answered, and whether the person has finished a free
/// session yet.
///
/// The full-screen paywall used to open on the first launch, before anyone
/// had heard a session. It now waits for a later launch, or for the first
/// free session to finish. The welcome step is the first launch only: an
/// update does not show it again, because [coldStarts] is already past 1.
/// A failed read leaves the launch count at 1 and the welcome unshown, so
/// the paywall stays out of the way.
class EngagementStore {
  EngagementStore._();

  static const _launchesKey = 'dh_cold_starts';
  static const _completionsKey = 'dh_free_completions';
  static const _welcomeKey = 'dh_welcome_seen';

  /// 1 until [recordColdStart] says otherwise, so a caller that races the
  /// write does not treat a brand-new install as a returning one.
  static int coldStarts = 1;

  /// False until this install has tapped through the welcome step, or the
  /// stored flag says it already has.
  static bool welcomeSeen = false;

  /// The splash routes to the welcome step only on the first cold start,
  /// and only until the person starts a session or skips.
  static bool get showWelcome => coldStarts < 2 && !welcomeSeen;

  static Future<void> recordColdStart() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final next = (prefs.getInt(_launchesKey) ?? 0) + 1;
      await prefs.setInt(_launchesKey, next);
      coldStarts = next;
      welcomeSeen = prefs.getBool(_welcomeKey) ?? false;
    } catch (_) {
      coldStarts = 1;
      welcomeSeen = false;
    }
  }

  /// The welcome step has been answered. Remembered across launches so the
  /// next cold start goes straight home.
  static Future<void> markWelcomeSeen() async {
    welcomeSeen = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_welcomeKey, true);
    } catch (_) {
      // The in-memory flag still keeps this process from showing it again.
    }
  }

  /// True only the first time a free session is finished on this install.
  static Future<bool> noteFreeCompletion() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final next = (prefs.getInt(_completionsKey) ?? 0) + 1;
      await prefs.setInt(_completionsKey, next);
      return next == 1;
    } catch (_) {
      return false;
    }
  }
}
