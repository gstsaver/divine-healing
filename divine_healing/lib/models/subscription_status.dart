/// One row from `sh_subscribers`, or the "no row" state for a signed-in
/// user who has never checked out.
///
/// The webhook (`supabase/functions/stripe-webhook`) writes rows here as
/// Stripe events fire. The app reads them to gate paid content.
class SubscriptionStatus {
  const SubscriptionStatus({
    required this.stripeStatus,
    required this.trialEndsAt,
    required this.currentPeriodEnd,
    required this.planName,
    this.store,
  });

  /// The "no subscription row" case — user is free tier.
  const SubscriptionStatus.none()
      : stripeStatus = null,
        trialEndsAt = null,
        currentPeriodEnd = null,
        planName = null,
        store = null;

  final String? stripeStatus;
  final DateTime? trialEndsAt;
  final DateTime? currentPeriodEnd;
  final String? planName;

  /// `play_store`, `app_store`, `stripe`, `gift`, and the sandbox variants.
  /// Null on rows written before the column existed. Read so a failed
  /// payment can open the store that actually has the card.
  final String? store;

  /// Does this user have access to the full paid catalog?
  ///
  /// - `trialing`/`active`/`past_due` → yes. `past_due` is the billing-issue
  ///   state the RevenueCat webhook writes for Play's grace period and
  ///   Apple's billing retry, and the same word Stripe uses while it retries
  ///   a charge. Access continues for that window.
  /// - `canceled` → yes until `currentPeriodEnd` passes (user paid for the
  ///   remainder of the period).
  /// - Anything else (`incomplete`, `unpaid`, no row) → no.
  bool get hasFullAccess {
    switch (stripeStatus) {
      case 'trialing':
      case 'active':
      case 'past_due':
        return true;
      case 'canceled':
        final end = currentPeriodEnd;
        return end != null && end.isAfter(DateTime.now());
      default:
        return false;
    }
  }

  bool get isTrialing => stripeStatus == 'trialing';
  bool get isActive => stripeStatus == 'active';

  /// The store could not take the renewal and is still retrying it.
  bool get isPastDue => stripeStatus == 'past_due';
  bool get isCanceledButActive =>
      stripeStatus == 'canceled' &&
      currentPeriodEnd != null &&
      currentPeriodEnd!.isAfter(DateTime.now());

  /// Whole days remaining in the trial (null if not trialing).
  int? get trialDaysLeft {
    if (!isTrialing || trialEndsAt == null) return null;
    final diff = trialEndsAt!.difference(DateTime.now());
    return diff.isNegative ? 0 : diff.inDays;
  }

  factory SubscriptionStatus.fromJson(Map<String, dynamic> j) {
    DateTime? parse(dynamic v) {
      if (v == null) return null;
      return DateTime.tryParse(v.toString());
    }

    return SubscriptionStatus(
      stripeStatus: j['subscription_status'] as String?,
      trialEndsAt: parse(j['trial_ends_at']),
      currentPeriodEnd: parse(j['current_period_end']),
      planName: j['plan_name'] as String?,
      store: j['store'] as String?,
    );
  }
}
