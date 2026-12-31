/// Firebase Analytics, wired for Google Ads conversion tracking.
///
/// The ad campaign runs on installs today, which brings cheap downloads that
/// never subscribe. The fix is to report the real conversion — a subscription
/// — back to Google Analytics, link that to Google Ads, and let the campaign
/// optimise for subscribers instead. [logSubscribed] is that conversion.
///
/// Everything here is a no-op until [init] runs, and [init] runs only after
/// Firebase.initializeApp() succeeds in main(). [init] turns collection on.
/// On iOS that matches FIREBASE_ANALYTICS_COLLECTION_ENABLED in Info.plist,
/// so first_open is recorded even if the Dart call is a moment late. If the
/// native config is missing, main() never calls [init] and analytics stays
/// off. An analytics call must never throw into the app, least of all the
/// purchase flow, so each is guarded.
import 'package:firebase_analytics/firebase_analytics.dart';

class AnalyticsService {
  AnalyticsService._();
  static final AnalyticsService instance = AnalyticsService._();

  FirebaseAnalytics? _analytics;

  /// True once Firebase is up and events will actually be sent.
  bool get enabled => _analytics != null;

  /// Call once, after Firebase.initializeApp() has succeeded. If Firebase is
  /// not configured this is never reached (main() catches the init failure),
  /// so the rest of the class stays dormant.
  Future<void> init() async {
    final a = FirebaseAnalytics.instance;
    await a.setAnalyticsCollectionEnabled(true);
    _analytics = a;
  }

  /// The person tapped Subscribe and a plan was resolved — intent to buy.
  /// Useful as a funnel step, but not the conversion itself.
  Future<void> logBeginCheckout({
    required bool annual,
    double? value,
    String? currency,
  }) async {
    final a = _analytics;
    if (a == null) return;
    try {
      await a.logBeginCheckout(
        value: value,
        currency: currency,
        items: [_item(annual: annual)],
      );
    } catch (_) {
      // Analytics must never interrupt a purchase.
    }
  }

  /// The conversion. Fires only when a subscription is genuinely purchased
  /// (not restored), and carries the value and currency the store charged, so
  /// Google Ads can optimise and bid on real subscribers.
  Future<void> logSubscribed({
    required bool annual,
    required double value,
    required String productId,
    String? currency,
  }) async {
    final a = _analytics;
    if (a == null) return;
    try {
      await a.logPurchase(
        value: value,
        // GA4 pairs value with a currency; default to USD if the store did
        // not supply one rather than drop the conversion value.
        currency: currency == null || currency.isEmpty ? 'USD' : currency,
        items: [_item(annual: annual, id: productId)],
      );
    } catch (_) {
      // Never break the post-purchase flow.
    }
  }

  AnalyticsEventItem _item({required bool annual, String? id}) =>
      AnalyticsEventItem(
        itemId: id,
        itemName: annual ? 'Annual subscription' : 'Monthly subscription',
        itemCategory: 'subscription',
      );

  /// Screen name from a GoRouter route. Same `screen_view` event the
  /// Firebase observer would send.
  Future<void> logScreen(String name) =>
      _event('screen_view', {'screen_name': name, 'screen_class': name},
          screen: name);

  /// The paywall was shown. [source] is the trigger: locked_content,
  /// first_free_session, later_launch, home, library, welcome, and so on.
  /// `welcome` is the first free session when it was started from the
  /// welcome step.
  Future<void> logPaywallView({required String source}) =>
      _event('paywall_view', {'source': source});

  Future<void> logPaywallDismiss({required String source}) =>
      _event('paywall_dismiss', {'source': source});

  Future<void> logLockedContentTap({
    String? contentId,
    String? contentType,
  }) =>
      _event('locked_content_tap', {
        if (contentId != null) 'content_id': _clip(contentId),
        if (contentType != null) 'content_type': _clip(contentType),
      });

  /// Playback actually started. Logged by the audio handler, which is the
  /// only place every play passes through — the session screen, the welcome
  /// step, and the lock-screen controls.
  ///
  /// `audio_play` is not a reserved GA4 name. [isPreview] is 1 or 0: GA4
  /// accepts a number, and a boolean parameter is not a supported type.
  /// [source] is a short token such as `player` or `welcome`.
  Future<void> logAudioPlay({
    required String contentId,
    required String title,
    required bool isPreview,
    String source = 'player',
  }) =>
      _event('audio_play', {
        'content_id': _clip(contentId),
        'title': _clip(title),
        'is_preview': isPreview ? 1 : 0,
        'source': _clip(source),
      });

  /// The loaded session played through to the end. Logged by the audio
  /// handler, next to the moment the player reports completion.
  ///
  /// `session_complete` is not reserved. `session_start` is, which is the
  /// name that gets dropped. Same parameters as [logAudioPlay].
  Future<void> logSessionComplete({
    required String contentId,
    required String title,
    required bool isPreview,
    String source = 'player',
  }) =>
      _event('session_complete', {
        'content_id': _clip(contentId),
        'title': _clip(title),
        'is_preview': isPreview ? 1 : 0,
        'source': _clip(source),
      });

  /// The first-launch welcome step was shown.
  Future<void> logWelcomeShown() => _event('welcome_shown', <String, Object>{});

  /// The person tapped "Start your free session". [contentId] is the preview
  /// that will play, when one could be chosen.
  Future<void> logWelcomeStart({String? contentId}) => _event('welcome_start', {
        if (contentId != null) 'content_id': _clip(contentId),
      });

  /// The person left the welcome step for home without starting a session.
  Future<void> logWelcomeSkip() => _event('welcome_skip', <String, Object>{});

  /// [method] is google, apple, email, or password.
  Future<void> logSignInStart({required String method}) =>
      _event('sign_in_start', {'method': method});

  /// The store sheet is about to open. [logBeginCheckout] still fires as
  /// well; this is the explicit funnel step beside it.
  Future<void> logPurchaseStart({
    required bool annual,
    required String productId,
    required bool hasTrial,
  }) =>
      _event('purchase_start', {
        'plan': annual ? 'annual' : 'monthly',
        'product_id': _clip(productId),
        'has_trial': hasTrial ? 1 : 0,
      });

  /// The plan being purchased includes a free trial, so the sheet is a
  /// trial start rather than an immediate charge. Fires *before* the store
  /// sheet, so a cancel is still counted. Kept for continuity with earlier
  /// funnels. The confirmed conversion is [logTrialStartedConfirmed].
  Future<void> logTrialStart({
    required bool annual,
    required String productId,
  }) =>
      _event('trial_start', {
        'plan': annual ? 'annual' : 'monthly',
        'product_id': _clip(productId),
      });

  /// The store and RevenueCat confirmed a free trial actually started.
  /// Fires only after a successful purchase whose entitlement period is a
  /// trial. Mark this as a GA4 key event and import it into Google Ads.
  Future<void> logTrialStartedConfirmed({
    required bool annual,
    required String productId,
  }) =>
      _event('trial_started_confirmed', {
        'plan': annual ? 'annual' : 'monthly',
        'product_id': _clip(productId),
      });

  /// The store and RevenueCat confirmed a paid subscription started with
  /// no free trial (ineligible customer, or a plan with no trial offer).
  /// Separate from [logTrialStartedConfirmed] so Ads can optimise for
  /// either. Restores do not fire this.
  Future<void> logSubscriptionPurchasedConfirmed({
    required bool annual,
    required String productId,
  }) =>
      _event('subscription_purchased_confirmed', {
        'plan': annual ? 'annual' : 'monthly',
        'product_id': _clip(productId),
      });

  /// The person tapped a plan card, before the store sheet. [plan] is
  /// monthly or annual.
  Future<void> logPlanSelected({required bool annual}) =>
      _event('plan_selected', {'plan': annual ? 'annual' : 'monthly'});

  Future<void> logPurchaseCancelled({required String productId}) =>
      _event('purchase_cancelled', {'product_id': _clip(productId)});

  Future<void> logPurchaseFailed({
    required String errorCode,
    String? productId,
  }) =>
      _event('purchase_failed', {
        'error_code': _clip(errorCode),
        if (productId != null) 'product_id': _clip(productId),
      });

  /// The failed-payment message was shown. [surface] is banner, profile or
  /// paywall. [reason] is past_due, grace_period or billing_issue.
  Future<void> logPaymentRecoveryShown({
    required String surface,
    required String reason,
  }) =>
      _event('payment_recovery_shown', {
        'surface': _clip(surface),
        'reason': _clip(reason),
      });

  /// The person tapped through to the store's payment page, or to support.
  /// [target] is play, app_store, stripe or support.
  Future<void> logPaymentRecoveryTapped({
    required String surface,
    required String target,
  }) =>
      _event('payment_recovery_tapped', {
        'surface': _clip(surface),
        'target': _clip(target),
      });

  /// The paywall's close was interrupted with a reminder of the free trial.
  /// [logPaywallDismiss] still fires only if they leave.
  Future<void> logPaywallExitPrompt({required String source}) =>
      _event('paywall_exit_prompt', {'source': source});

  /// The person opted in to a local reminder. [kind] is `daily` or `trial`.
  Future<void> logReminderOptIn({required String kind}) =>
      _event('reminder_opt_in', {'kind': _clip(kind)});

  /// A starter-journey day was completed for the first time. [day] is 1–7.
  Future<void> logStarterJourneyDayComplete({
    required int day,
    required String contentId,
  }) =>
      _event('starter_journey_day_complete', {
        'day': day,
        'content_id': _clip(contentId),
      });

  Future<void> _event(
    String name,
    Map<String, Object> parameters, {
    String? screen,
  }) async {
    final a = _analytics;
    if (a == null) return;
    try {
      if (screen != null) {
        await a.logScreenView(screenName: screen, screenClass: screen);
        return;
      }
      await a.logEvent(name: name, parameters: parameters);
    } catch (_) {
      // Analytics must never interrupt the app.
    }
  }

  static String _clip(String value) =>
      value.length <= 100 ? value : value.substring(0, 100);
}
