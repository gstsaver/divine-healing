import '../../config/support.dart';
import '../../models/subscription_status.dart';

/// Where a failed renewal should send the person.
enum RecoveryTarget {
  /// Google Play subscription management for this app.
  play,

  /// Apple's subscription list. It has no per-app deep link.
  appStore,

  /// A Stripe billing portal RevenueCat handed back.
  stripe,

  /// No store page we can open. Email support instead.
  support,
}

extension RecoveryTargetAnalytics on RecoveryTarget {
  /// GA4 parameter value. Short, stable, and not the enum's Dart name.
  String get analyticsValue {
    switch (this) {
      case RecoveryTarget.play:
        return 'play';
      case RecoveryTarget.appStore:
        return 'app_store';
      case RecoveryTarget.stripe:
        return 'stripe';
      case RecoveryTarget.support:
        return 'support';
    }
  }
}

/// One place the button can open.
class RecoveryDestination {
  const RecoveryDestination({required this.target, required this.uri});

  final RecoveryTarget target;
  final Uri uri;
}

/// What the banner, the profile card and the paywall say, and where the
/// button goes. Built only when [PaymentRecovery.shouldPrompt] is true.
class RecoveryMessage {
  const RecoveryMessage({
    required this.title,
    required this.body,
    required this.buttonLabel,
    required this.destination,
  });

  final String title;
  final String body;
  final String buttonLabel;
  final RecoveryDestination destination;
}

/// A billing problem read from RevenueCat, not from Supabase.
///
/// `sh_subscribers.subscription_status` is `past_due` after a BILLING_ISSUE
/// webhook. That is Play's grace period and Apple's billing retry: the row
/// still grants access. Account hold is the Play state after grace, when
/// the store has suspended the subscription but it can still be recovered.
/// The webhook has no separate status for it — an EXPIRATION becomes
/// `canceled`, which is also what a voluntary cancel writes. RevenueCat's
/// `billingIssuesDetectedAt` (and a grace period that has not ended) is the
/// signal that distinguishes a failed payment from a cancel.
class StoreBillingSignal {
  const StoreBillingSignal({
    this.billingIssueDetectedAt,
    this.gracePeriodExpiresAt,
    this.managementUrl,
    this.productIdentifier,
    this.store,
  });

  final DateTime? billingIssueDetectedAt;
  final DateTime? gracePeriodExpiresAt;

  /// RevenueCat's per-subscription management URL, when the store returned
  /// one. Null once the subscription is no longer active, which is account
  /// hold — the button then builds the Play or App Store link itself.
  final String? managementUrl;

  /// Store product id, such as `divine_healing_monthly` or
  /// `divine_healing_annual:annual`.
  final String? productIdentifier;

  /// `play_store`, `app_store`, `stripe`, `promotional`, or another label
  /// the mapper produced. Sandbox rows from Supabase (`play_store_sandbox`)
  /// are recognised by the same prefixes.
  final String? store;
}

/// Android application id. The Play subscription deep link requires it.
const String playPackageName = 'com.divinehealing.app';

/// Decides when to ask someone to fix a failed renewal, and which page the
/// button opens. No network and no widgets, so the rules can be tested
/// without a store.
class PaymentRecovery {
  PaymentRecovery._();

  static final Uri appleSubscriptions =
      Uri.https('apps.apple.com', '/account/subscriptions');

  /// True when this person should see the payment message.
  ///
  /// `past_due` is enough on its own: the webhook writes it for a billing
  /// issue, and the app may not have reached RevenueCat yet. A billing issue
  /// or an open grace period from the store covers account hold, where the
  /// row may already say `canceled`. Gift, owner, reviewer and promotional
  /// rows are not a declined card.
  static bool shouldPrompt({
    required SubscriptionStatus status,
    StoreBillingSignal? signal,
    DateTime? now,
  }) {
    final store = signal?.store ?? status.store;
    if (_isNonBilling(store)) return false;
    if (status.isPastDue) return true;
    return _storeSaysBillingProblem(signal, now ?? DateTime.now());
  }

  /// `past_due`, `grace_period` or `billing_issue`. The Supabase row wins
  /// when it is already past due, because that is the state the paywall
  /// and the audio rules read.
  static String reason({
    required SubscriptionStatus status,
    StoreBillingSignal? signal,
    DateTime? now,
  }) {
    if (status.isPastDue) return 'past_due';
    final clock = now ?? DateTime.now();
    final grace = signal?.gracePeriodExpiresAt;
    if (grace != null && grace.isAfter(clock)) return 'grace_period';
    return 'billing_issue';
  }

  /// The message, or null when there is nothing to recover.
  static RecoveryMessage? messageFor({
    required SubscriptionStatus status,
    StoreBillingSignal? signal,
    required bool androidDevice,
    required bool web,
    DateTime? now,
  }) {
    if (!shouldPrompt(status: status, signal: signal, now: now)) return null;
    final destination = resolveDestination(
      status: status,
      signal: signal,
      androidDevice: androidDevice,
      web: web,
    );
    final open = status.hasFullAccess;
    final place = _place(destination.target);
    final String body;
    final String button;
    if (place == null) {
      button = 'Email support';
      body = open
          ? 'Your sessions stay open for now. Email us and we will help '
              'you update the payment method on your subscription.'
          : 'Your subscription is paused because the payment did not go '
              'through. Email us and we will help you update it.';
    } else {
      button = 'Update payment method';
      body = open
          ? 'Your sessions stay open for now. Update your payment method '
              'in $place so your subscription can renew.'
          : 'Your subscription is paused because the payment did not go '
              'through. Update your payment method in $place to restore '
              'your sessions.';
    }
    return RecoveryMessage(
      title: "We couldn't take your payment",
      body: body,
      buttonLabel: button,
      destination: destination,
    );
  }

  /// Play or App Store management, a Stripe portal, or a support email.
  ///
  /// A management URL from the store is used as-is. It is null for an
  /// inactive subscription, so account hold falls through to the link we
  /// build from the product id and this app's package name.
  static RecoveryDestination resolveDestination({
    required SubscriptionStatus status,
    StoreBillingSignal? signal,
    required bool androidDevice,
    required bool web,
  }) {
    final given = _https(signal?.managementUrl);
    if (given != null) {
      return RecoveryDestination(target: _targetForHost(given), uri: given);
    }

    final store = signal?.store ?? status.store;
    if (_isStripe(store)) {
      return RecoveryDestination(
          target: RecoveryTarget.support, uri: _mailto());
    }
    if (_isApple(store)) {
      return RecoveryDestination(
        target: RecoveryTarget.appStore,
        uri: appleSubscriptions,
      );
    }
    if (_isPlay(store)) {
      return RecoveryDestination(
        target: RecoveryTarget.play,
        uri: playSubscriptions(
          sku: playSku(
            productId: signal?.productIdentifier,
            planName: status.planName,
          ),
        ),
      );
    }
    // Web purchases are Stripe. Guessing a mobile store from the browser
    // would open the wrong page.
    if (web) {
      return RecoveryDestination(
          target: RecoveryTarget.support, uri: _mailto());
    }
    if (androidDevice) {
      return RecoveryDestination(
        target: RecoveryTarget.play,
        uri: playSubscriptions(
          sku: playSku(
            productId: signal?.productIdentifier,
            planName: status.planName,
          ),
        ),
      );
    }
    return RecoveryDestination(
      target: RecoveryTarget.appStore,
      uri: appleSubscriptions,
    );
  }

  /// `https://play.google.com/store/account/subscriptions?package=…&sku=…`
  ///
  /// [sku] is omitted when we do not know which plan, and the page then
  /// lists this app's subscriptions.
  static Uri playSubscriptions({String? sku}) {
    return Uri.https('play.google.com', '/store/account/subscriptions', {
      'package': playPackageName,
      if (sku != null && sku.isNotEmpty) 'sku': sku,
    });
  }

  /// Play product id for the deep link.
  ///
  /// RevenueCat sometimes appends the base plan (`divine_healing_annual:annual`).
  /// The Play link wants the product id only. An Apple id is not a Play sku.
  static String? playSku({String? productId, String? planName}) {
    final raw = productId?.split(':').first.trim();
    if (raw != null && raw.isNotEmpty) {
      final lower = raw.toLowerCase();
      final apple = lower.startsWith('com.divinehealing.app');
      if (!apple && (lower.contains('monthly') || lower.contains('annual'))) {
        return raw;
      }
    }
    final plan = (planName ?? '').toLowerCase();
    if (plan.contains('annual')) return 'divine_healing_annual';
    if (plan.contains('monthly')) return 'divine_healing_monthly';
    return null;
  }

  static bool _storeSaysBillingProblem(
      StoreBillingSignal? signal, DateTime now) {
    if (signal == null) return false;
    if (signal.billingIssueDetectedAt != null) return true;
    final grace = signal.gracePeriodExpiresAt;
    return grace != null && grace.isAfter(now);
  }

  static bool _isNonBilling(String? store) {
    switch ((store ?? '').toLowerCase()) {
      case 'gift':
      case 'owner':
      case 'review':
      case 'promotional':
        return true;
      default:
        return false;
    }
  }

  static bool _isPlay(String? store) =>
      (store ?? '').toLowerCase().contains('play');

  static bool _isApple(String? store) {
    final s = (store ?? '').toLowerCase();
    return s.contains('app_store') || s == 'appstore' || s.contains('mac_app');
  }

  static bool _isStripe(String? store) =>
      (store ?? '').toLowerCase().contains('stripe');

  static Uri? _https(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.host.isEmpty) return null;
    if (uri.scheme != 'https' && uri.scheme != 'http') return null;
    return uri;
  }

  static RecoveryTarget _targetForHost(Uri uri) {
    final host = uri.host.toLowerCase();
    if (host.contains('play.google.com')) return RecoveryTarget.play;
    if (host.contains('apple.com')) return RecoveryTarget.appStore;
    if (host.contains('stripe.com')) return RecoveryTarget.stripe;
    return RecoveryTarget.stripe;
  }

  /// Null when the button is an email rather than a store page. The copy
  /// then does not name a store.
  static String? _place(RecoveryTarget target) {
    switch (target) {
      case RecoveryTarget.play:
        return 'Google Play';
      case RecoveryTarget.appStore:
        return 'the App Store';
      case RecoveryTarget.stripe:
        return 'your billing page';
      case RecoveryTarget.support:
        return null;
    }
  }

  static Uri _mailto() =>
      Support.mailto(subject: 'Update my subscription payment');
}
