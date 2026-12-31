import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb, visibleForTesting;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../config/plan_fallback.dart';
import '../../providers/auth_providers.dart';
import '../../providers/content_providers.dart';
import '../../providers/subscription_providers.dart';
import '../../services/analytics_service.dart';
import '../../services/auth_return.dart';
import '../../services/purchases_service.dart';
import '../../theme.dart';
import '../billing/payment_recovery.dart';
import '../billing/payment_recovery_banner.dart';
import '../reminders/reminder_prompt.dart';
import 'open_paywall.dart';
import 'plan_comparison.dart';
import 'plan_price_header.dart';

/// The close button reminds them of the trial only when the store is
/// actually offering one. An ineligible customer is not promised a trial
/// on the way out.
@visibleForTesting
bool paywallShouldRemindTrial(List<PlanOffer>? offers) =>
    offers != null && offers.isNotEmpty && offers.any((o) => o.hasFreeTrial);

/// Where this device cancels a subscription. The timeline, the exit
/// reminder and the trial notification use the same words.
String paywallStoreName() {
  switch (defaultTargetPlatform) {
    case TargetPlatform.iOS:
      return 'the App Store';
    case TargetPlatform.android:
      return 'Google Play';
    default:
      return 'Google Play or the App Store';
  }
}

@visibleForTesting
String paywallExitBody({
  required String trialLabel,
  required String storeName,
}) =>
    'Your $trialLabel costs nothing today. Cancel anytime in $storeName '
    'before it ends and you will not be charged.';

/// A dismissible subscription page.
///
/// It is not shown on the first cold start. It opens when someone taps locked
/// content, when they finish their first free session, or on a later launch
/// (see [MainShell]). The close button stays: a hard paywall would block the
/// free tier and be rejected by both stores.
///
/// [source] is the analytics trigger. [returnTo] is the screen a completed
/// trial sends them back to — the session they wanted, not Home.
///
/// Mobile only: prices come from RevenueCat ([storePlanOffersProvider]). On
/// web, or when the store cannot be reached, there are no offers and it closes.
class PaywallScreen extends ConsumerStatefulWidget {
  const PaywallScreen({
    super.key,
    this.source = 'direct',
    this.returnTo,
  });

  final String source;
  final String? returnTo;

  @override
  ConsumerState<PaywallScreen> createState() => _PaywallScreenState();
}

class _PaywallScreenState extends ConsumerState<PaywallScreen> {
  bool _busy = false;
  bool _purchaseDone = false;
  bool _loggedView = false;
  bool _exitPromptOpen = false;

  void _logViewOnce() {
    if (_loggedView) return;
    _loggedView = true;
    AnalyticsService.instance.logPaywallView(source: widget.source);
  }

  void _close({bool purchased = false}) {
    final bought = purchased || _purchaseDone;
    if (!bought) {
      AnalyticsService.instance.logPaywallDismiss(source: widget.source);
    }
    final dest = bought ? AuthReturn.sanitize(widget.returnTo) : null;
    if (dest != null) {
      context.go(dest);
      return;
    }
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/');
    }
  }

  /// Close, unless the store is offering a free trial. Then a short reminder
  /// comes first. Starting it buys the annual plan, which is the recommended
  /// card. Leaving is what logs [AnalyticsService.logPaywallDismiss].
  Future<void> _requestClose() async {
    if (_busy || _exitPromptOpen) return;
    final offers = ref.read(storePlanOffersProvider).valueOrNull;
    if (!paywallShouldRemindTrial(offers)) {
      _close();
      return;
    }
    final trial = _preferredTrial(offers!);
    _exitPromptOpen = true;
    AnalyticsService.instance.logPaywallExitPrompt(source: widget.source);
    final start = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Before you go'),
        content: Text(
          paywallExitBody(
            trialLabel: trial.freeTrialLabel ?? 'free trial',
            storeName: paywallStoreName(),
          ),
        ),
        actions: [
          TextButton(
            key: const Key('paywall-exit-decline'),
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('No thanks'),
          ),
          ElevatedButton(
            key: const Key('paywall-exit-start'),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Start free trial'),
          ),
        ],
      ),
    );
    _exitPromptOpen = false;
    if (!mounted) return;
    if (start == true) {
      await _buy(annual: trial.annual);
      return;
    }
    if (start == false) _close();
  }

  /// Annual when it has a trial, otherwise the first trial on the list.
  PlanOffer _preferredTrial(List<PlanOffer> offers) {
    for (final offer in offers) {
      if (offer.annual && offer.hasFreeTrial) return offer;
    }
    return offers.firstWhere((o) => o.hasFreeTrial);
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(subscriptionStatusProvider).valueOrNull;
    final signal = ref.watch(billingSignalProvider).valueOrNull;
    if (status != null) {
      final recovery = PaymentRecovery.messageFor(
        status: status,
        signal: signal,
        androidDevice:
            !kIsWeb && defaultTargetPlatform == TargetPlatform.android,
        web: kIsWeb,
      );
      if (recovery != null) {
        return PaymentRecoveryScreen(
          message: recovery,
          reason: PaymentRecovery.reason(status: status, signal: signal),
          onClose: _busy ? () {} : () => _close(),
        );
      }
    }

    _logViewOnce();
    final sessionCount = ref.watch(sessionCountProvider);
    final offersAsync = ref.watch(storePlanOffersProvider);
    final offers = offersAsync.asData?.value;
    // While the store is loading, lead with the trial this app sells. Once
    // the offers arrive, an ineligible customer — who the store gives no
    // trial — is not promised one.
    final trialLabel = _trialLabel(offers);
    final showTrial = trialLabel != null;
    final trialDays = _trialDays(offers);

    return Scaffold(
      backgroundColor: DHColors.sageMist,
      body: SafeArea(
        child: Stack(
          children: [
            ListView(
              padding: const EdgeInsets.fromLTRB(20, 56, 20, 28),
              children: [
                Text(
                  showTrial
                      ? _tryFreeHeadline(trialDays)
                      : 'Unlock the full library',
                  textAlign: TextAlign.center,
                  style:
                      DHTypography.heading(size: 26, weight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Text(
                  showTrial
                      ? 'Cancel anytime. \$0 today. After the trial your '
                          'chosen plan starts, unless you have cancelled in '
                          '${paywallStoreName()}.'
                      : 'Every guided session, journaling, and the written guides.',
                  textAlign: TextAlign.center,
                  style: DHTypography.body(size: 14, color: DHColors.secondary),
                ),
                const SizedBox(height: 16),
                if (showTrial) ...[
                  _TrialTimeline(trialDays: trialDays),
                  const SizedBox(height: 16),
                ],
                offersAsync.when(
                  data: (offers) {
                    if (offers.isEmpty) return _unavailable();
                    final sorted = _sorted(offers);
                    final comparison = _comparison(sorted);
                    return Column(
                      children: [
                        for (var i = 0; i < sorted.length; i++) ...[
                          if (i > 0) const SizedBox(height: 12),
                          _offerCard(sorted[i], comparison),
                        ],
                      ],
                    );
                  },
                  loading: () => const Padding(
                    padding: EdgeInsets.symmetric(vertical: 48),
                    child: Center(
                      child: SizedBox(
                        width: 28,
                        height: 28,
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      ),
                    ),
                  ),
                  error: (_, __) => _unavailable(),
                ),
                const SizedBox(height: 16),
                ...PlanFallback.benefits(sessionCount).map(
                  (b) => Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        const Icon(Icons.check_circle_outline,
                            size: 16, color: DHColors.mossGreen),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(b, style: DHTypography.body(size: 13)),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: _busy ? null : _restore,
                  child: const Text('Restore purchases'),
                ),
                TextButton(
                  key: const Key('paywall-maybe-later'),
                  onPressed: _busy ? null : _requestClose,
                  child: Text(
                    'Maybe later',
                    style:
                        DHTypography.body(size: 13, color: DHColors.secondary),
                  ),
                ),
                const SizedBox(height: 4),
                // Apple 3.1.2 requires the subscription terms and functional
                // links to the Terms of Use and Privacy Policy on the paywall.
                Text(
                  'Subscriptions renew automatically until you cancel. After '
                  'a free trial you are charged the discounted price shown on '
                  'the plan, and then the full price. Cancel anytime in '
                  'Google Play or the App Store, at least 24 hours before '
                  'renewal, and you will not be charged for the next period.',
                  textAlign: TextAlign.center,
                  style: DHTypography.body(
                    size: 12,
                    color: DHColors.secondary,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    TextButton(
                      onPressed: () => context.push('/terms'),
                      child: Text('Terms',
                          style: DHTypography.body(
                              size: 12, color: DHColors.forestGreen)),
                    ),
                    Text('·',
                        style: DHTypography.body(
                            size: 12, color: DHColors.secondary)),
                    TextButton(
                      onPressed: () => context.push('/privacy'),
                      child: Text('Privacy',
                          style: DHTypography.body(
                              size: 12, color: DHColors.forestGreen)),
                    ),
                  ],
                ),
              ],
            ),
            Positioned(
              top: 4,
              right: 4,
              child: IconButton(
                icon: const Icon(Icons.close, color: DHColors.forestGreen),
                onPressed: _busy ? null : _requestClose,
                tooltip: 'Close',
              ),
            ),
            if (_busy)
              const Positioned.fill(
                child: ColoredBox(
                  color: Color(0x33000000),
                  child: Center(child: CircularProgressIndicator()),
                ),
              ),
          ],
        ),
      ),
    );
  }

  List<PlanOffer> _sorted(List<PlanOffer> offers) => [...offers]
    ..sort((a, b) => a.annual == b.annual ? 0 : (a.annual ? -1 : 1));

  /// The trial the headline should name. While the store is still loading,
  /// or when it returned nothing, this is the 7-day trial the app sells.
  /// A loaded list with no trial returns null so nobody is promised one.
  String? _trialLabel(List<PlanOffer>? offers) {
    if (offers == null || offers.isEmpty) return '7-day free trial';
    final trials = offers.where((o) => o.hasFreeTrial).toList();
    if (trials.isEmpty) return null;
    for (final offer in trials) {
      if (offer.annual && offer.freeTrialLabel != null)
        return offer.freeTrialLabel;
    }
    return trials.first.freeTrialLabel;
  }

  String _tryFreeHeadline(int? trialDays) {
    if (trialDays == null) return 'Try free, cancel anytime';
    if (trialDays == 1) return 'Try free for 1 day, cancel anytime';
    return 'Try free for $trialDays days, cancel anytime';
  }

  int? _trialDays(List<PlanOffer>? offers) {
    if (offers == null || offers.isEmpty) return 7;
    for (final offer in offers) {
      if (offer.annual && offer.freeTrialDays != null)
        return offer.freeTrialDays;
    }
    for (final offer in offers) {
      if (offer.freeTrialDays != null) return offer.freeTrialDays;
    }
    return null;
  }

  PlanComparison? _comparison(List<PlanOffer> offers) {
    PlanOffer? annual;
    PlanOffer? monthly;
    for (final offer in offers) {
      if (offer.annual) {
        annual ??= offer;
      } else {
        monthly ??= offer;
      }
    }
    if (annual == null || monthly == null) return null;
    return PlanComparison.of(annual: annual, monthly: monthly);
  }

  Widget _unavailable() => Padding(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: Text(
          'Subscriptions are not available right now. Please try again shortly.',
          textAlign: TextAlign.center,
          style: DHTypography.body(size: 13, color: DHColors.secondary),
        ),
      );

  Widget _offerCard(PlanOffer offer, PlanComparison? comparison) {
    final highlighted = offer.annual;
    final showSavings = highlighted && comparison != null;

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: highlighted
            ? DHColors.softSage.withValues(alpha: 0.55)
            : Colors.white,
        borderRadius: BorderRadius.circular(DHRadius.card),
        border: Border.all(
          color: highlighted
              ? DHColors.forestGreen
              : DHColors.sunlightGold.withValues(alpha: 0.45),
          width: highlighted ? 2 : 1,
        ),
        boxShadow: DHShadows.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (highlighted)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 6),
              color: DHColors.forestGreen,
              child: Text(
                'RECOMMENDED',
                textAlign: TextAlign.center,
                style: DHTypography.caption(color: Colors.white).copyWith(
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        offer.annual ? 'ANNUAL' : 'MONTHLY',
                        style:
                            DHTypography.caption(color: DHColors.forestGreen),
                      ),
                    ),
                    if (offer.percentOff != null)
                      _discountPill(offer.percentOff!),
                  ],
                ),
                if (showSavings) ...[
                  const SizedBox(height: 6),
                  Text(
                    comparison.savingsLine,
                    style: DHTypography.body(
                      size: 14,
                      weight: FontWeight.w700,
                      color: DHColors.forestGreen,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    comparison.equivalentLine,
                    style:
                        DHTypography.body(size: 13, color: DHColors.secondary),
                  ),
                ],
                const SizedBox(height: 6),
                PlanPriceHeader(
                  headline: offer.trialHeadline,
                  price: offer.hasFreeTrial
                      ? offer.todayLabel
                      : offer.displayPrice,
                  period: offer.hasFreeTrial ? null : offer.displayPeriodLabel,
                  disclosure: offer.disclosureLine,
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: highlighted
                      ? ElevatedButton(
                          key: const Key('paywall-annual'),
                          onPressed: _busy ? null : () => _buy(annual: true),
                          child: Text(offer.buttonLabel),
                        )
                      : OutlinedButton(
                          key: const Key('paywall-monthly'),
                          onPressed: _busy ? null : () => _buy(annual: false),
                          child: Text(offer.buttonLabel),
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _discountPill(int percentOff) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: DHColors.strawberryBlush.withOpacity(0.18),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text('$percentOff% OFF',
            style: DHTypography.caption(color: DHColors.strawberryBlush)
                .copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.5)),
      );

  /// Hands RevenueCat the Supabase uid before buying, so the purchase attaches
  /// to the person (anonymous or signed in) rather than to the device — the
  /// same uid the webhook writes and Storage RLS checks.
  Future<bool> _ensureReady() async {
    final user = ref.read(authServiceProvider)?.currentUser;
    if (user == null) return false;
    await PurchasesService.instance
        .configure(userId: user.id, email: user.email);
    return true;
  }

  Future<void> _buy({required bool annual}) async {
    if (!PurchasesService.isAvailable) return;
    setState(() => _busy = true);
    try {
      if (!await _ensureReady()) {
        _say('Could not reach the server. Please check your connection and '
            'try again.');
        return;
      }
      final service = PurchasesService.instance;
      final packages = await service.plans();
      if (packages.isEmpty) {
        _say('Subscriptions are not available right now. Please try again '
            'shortly.');
        return;
      }
      // Match on the product id, not RevenueCat's package type: a dot-prefixed
      // match would fall through to the monthly package on Android.
      final wanted = annual ? 'annual' : 'monthly';
      final package = packages.firstWhere(
        (p) => p.storeProduct.identifier.contains(wanted),
        orElse: () => packages.first,
      );

      AnalyticsService.instance.logPlanSelected(annual: annual);
      AnalyticsService.instance.logBeginCheckout(
        annual: annual,
        value: package.storeProduct.price,
        currency: package.storeProduct.currencyCode,
      );

      final hasTrial = ref
              .read(storePlanOffersProvider)
              .valueOrNull
              ?.any((o) => o.annual == annual && o.hasFreeTrial) ??
          false;
      final outcome = await service.buy(package, hasTrial: hasTrial);
      if (!mounted) return;
      switch (outcome) {
        case PurchaseOutcome.purchased:
          AnalyticsService.instance.logSubscribed(
            annual: annual,
            value: package.storeProduct.price,
            currency: package.storeProduct.currencyCode,
            productId: package.storeProduct.identifier,
          );
          await _waitForEntitlementThenClose(
            offerSignIn: true,
            offerTrialReminder: hasTrial,
          );
        case PurchaseOutcome.restored:
          await _waitForEntitlementThenClose(offerSignIn: false);
        case PurchaseOutcome.cancelled:
          break;
        case PurchaseOutcome.nothingToRestore:
        case PurchaseOutcome.failed:
          _say(service.lastError ??
              'The purchase did not complete. You have not been charged.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore() async {
    if (!PurchasesService.isAvailable) return;
    setState(() => _busy = true);
    try {
      if (!await _ensureReady()) {
        _say('Could not reach the server. Please try again.');
        return;
      }
      final service = PurchasesService.instance;
      final outcome = await service.restore();
      if (!mounted) return;
      switch (outcome) {
        case PurchaseOutcome.restored:
        case PurchaseOutcome.purchased:
          await _waitForEntitlementThenClose(offerSignIn: false);
        case PurchaseOutcome.nothingToRestore:
          _say('No previous purchase found on this account.');
        case PurchaseOutcome.cancelled:
        case PurchaseOutcome.failed:
          _say(service.lastError ?? 'Could not restore purchases.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The store confirms instantly, but the entitlement only lands once
  /// RevenueCat's webhook has written `sh_subscribers`. Wait for it, then
  /// close the paywall so the person returns to what they wanted to open.
  ///
  /// A guest is offered sign-in afterwards. It is optional: the trial is
  /// already attached to their anonymous session.
  Future<void> _waitForEntitlementThenClose({
    required bool offerSignIn,
    bool offerTrialReminder = false,
  }) async {
    for (var attempt = 0; attempt < 10; attempt++) {
      ref.invalidate(subscriptionStatusProvider);
      final status = await ref.read(subscriptionStatusProvider.future);
      if (status.hasFullAccess) {
        if (!mounted) return;
        await _leaveAfterPurchase(
          offerSignIn: offerSignIn,
          offerTrialReminder: offerTrialReminder,
          trialEndsAt: status.trialEndsAt,
        );
        return;
      }
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    if (!mounted) return;
    _say('Payment received. Your access will appear in a moment.');
    await _leaveAfterPurchase(
      offerSignIn: offerSignIn,
      offerTrialReminder: offerTrialReminder,
    );
  }

  Future<void> _leaveAfterPurchase({
    required bool offerSignIn,
    bool offerTrialReminder = false,
    DateTime? trialEndsAt,
  }) async {
    if (offerSignIn && !ref.read(isSignedInProvider)) {
      final signIn = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Your free trial has started'),
          content: const Text(
            '\$0 today. Sign in if you want this trial on your other '
            'devices. You can skip this — it is already active on this one.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Not now'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Sign in'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      _purchaseDone = true;
      if (signIn == true) {
        openSignIn(
          context,
          returnTo: AuthReturn.sanitize(widget.returnTo) ?? '/',
        );
        return;
      }
    } else if (mounted) {
      _say('You are all set. Enjoy.');
    }
    if (offerTrialReminder && mounted) {
      final ends = trialEndsAt ??
          await PurchasesService.instance.trialEndsAt() ??
          DateTime.now().add(const Duration(days: 7));
      if (mounted) {
        await maybeAskTrialReminder(
          context,
          trialEndsAt: ends,
          storeName: paywallStoreName(),
        );
      }
    }
    if (mounted) _close(purchased: true);
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}

/// Today, then the day the trial ends. The line says where to cancel. An
/// optional local reminder can be offered after the trial actually starts.
class _TrialTimeline extends StatelessWidget {
  const _TrialTimeline({this.trialDays});

  /// Null when the store named a trial but not its length.
  final int? trialDays;

  String get _endTitle => trialDays == null ? 'Trial ends' : 'Day $trialDays';

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(DHRadius.card),
        border:
            Border.all(color: DHColors.sunlightGold.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _milestone(
            title: 'Today',
            detail: 'Full access, and nothing to pay',
            continued: true,
          ),
          _milestone(
            title: _endTitle,
            detail: 'Your plan starts, unless you have cancelled',
            continued: false,
          ),
          const SizedBox(height: 4),
          Text(
            'Cancel anytime in ${paywallStoreName()} before then and you '
            'will not be charged.',
            style: DHTypography.body(
              size: 13,
              color: DHColors.secondary,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _milestone({
    required String title,
    required String detail,
    required bool continued,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 16,
          child: Column(
            children: [
              Container(
                width: 10,
                height: 10,
                margin: const EdgeInsets.only(top: 4),
                decoration: const BoxDecoration(
                  color: DHColors.sunlightGold,
                  shape: BoxShape.circle,
                ),
              ),
              if (continued)
                Container(
                  width: 2,
                  height: 28,
                  margin: const EdgeInsets.symmetric(vertical: 3),
                  color: DHColors.sunlightGold.withValues(alpha: 0.75),
                ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(bottom: continued ? 2 : 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: DHTypography.heading(size: 16)),
                const SizedBox(height: 2),
                Text(
                  detail,
                  style: DHTypography.body(size: 13, color: DHColors.secondary),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
