import 'package:divine_healing/features/billing/payment_recovery.dart';
import 'package:divine_healing/features/billing/payment_recovery_banner.dart';
import 'package:divine_healing/features/paywall/paywall_screen.dart';
import 'package:divine_healing/models/subscription_status.dart';
import 'package:divine_healing/services/purchases_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

void main() {
  final pastDue = SubscriptionStatus(
    stripeStatus: 'past_due',
    trialEndsAt: null,
    currentPeriodEnd: DateTime.utc(2026, 12, 20),
    planName: 'Annual',
    store: 'play_store',
  );

  tearDown(PaymentRecoveryPrompt.reset);

  test('past_due opens the Play subscription page for this app and plan', () {
    final message = PaymentRecovery.messageFor(
      status: pastDue,
      androidDevice: true,
      web: false,
    );

    expect(message, isNotNull);
    expect(message!.title, "We couldn't take your payment");
    expect(message.body, contains('stay open'));
    expect(message.body, contains('Google Play'));
    expect(message.buttonLabel, 'Update payment method');
    expect(message.destination.target, RecoveryTarget.play);
    expect(message.destination.uri.host, 'play.google.com');
    expect(message.destination.uri.queryParameters['package'],
        'com.divinehealing.app');
    expect(message.destination.uri.queryParameters['sku'],
        'divine_healing_annual');
    expect(
      PaymentRecovery.reason(status: pastDue),
      'past_due',
    );
  });

  test('a Play product id with a base-plan suffix still deep-links the product',
      () {
    final uri = PaymentRecovery.playSubscriptions(
      sku: PaymentRecovery.playSku(productId: 'divine_healing_monthly:monthly'),
    );
    expect(uri.queryParameters['sku'], 'divine_healing_monthly');
    expect(uri.queryParameters['package'], 'com.divinehealing.app');
  });

  test('an Apple product id is not used as a Play sku', () {
    expect(
      PaymentRecovery.playSku(
        productId: 'com.divinehealing.app.monthly',
        planName: 'Monthly',
      ),
      'divine_healing_monthly',
    );
  });

  test('account hold uses the store billing issue when the row says canceled',
      () {
    final now = DateTime.utc(2026, 12, 13);
    final status = SubscriptionStatus(
      stripeStatus: 'canceled',
      trialEndsAt: null,
      currentPeriodEnd: DateTime.utc(2026, 12, 1),
      planName: 'Monthly',
      store: 'play_store',
    );
    const signal = StoreBillingSignal(
      billingIssueDetectedAt: null,
      gracePeriodExpiresAt: null,
      productIdentifier: 'divine_healing_monthly',
      store: 'play_store',
    );
    // No dates yet: a voluntary cancel. The billing issue is what changes it.
    expect(
      PaymentRecovery.shouldPrompt(status: status, signal: signal, now: now),
      isFalse,
    );

    final withIssue = StoreBillingSignal(
      billingIssueDetectedAt: DateTime.utc(2026, 12, 1),
      gracePeriodExpiresAt: DateTime.utc(2026, 12, 8),
      productIdentifier: 'divine_healing_annual:annual',
      store: 'play_store',
    );
    expect(
      PaymentRecovery.shouldPrompt(status: status, signal: withIssue, now: now),
      isTrue,
    );
    expect(
      PaymentRecovery.reason(status: status, signal: withIssue, now: now),
      'billing_issue',
    );
    final message = PaymentRecovery.messageFor(
      status: status,
      signal: withIssue,
      androidDevice: true,
      web: false,
      now: now,
    );
    expect(message!.body, contains('paused'));
    expect(message.destination.uri.queryParameters['sku'],
        'divine_healing_annual');
  });

  test('an open grace period is its own reason when the row is not past_due',
      () {
    final now = DateTime.utc(2026, 12, 13);
    final status = SubscriptionStatus(
      stripeStatus: 'active',
      trialEndsAt: null,
      currentPeriodEnd: DateTime.utc(2026, 12, 20),
      planName: 'Monthly',
      store: 'play_store',
    );
    final signal = StoreBillingSignal(
      gracePeriodExpiresAt: DateTime.utc(2026, 12, 16),
      store: 'play_store',
    );
    expect(
      PaymentRecovery.shouldPrompt(status: status, signal: signal, now: now),
      isTrue,
    );
    expect(
      PaymentRecovery.reason(status: status, signal: signal, now: now),
      'grace_period',
    );

    final expired = StoreBillingSignal(
      gracePeriodExpiresAt: DateTime.utc(2026, 12, 1),
      store: 'play_store',
    );
    expect(
      PaymentRecovery.shouldPrompt(status: status, signal: expired, now: now),
      isFalse,
    );
  });

  test('a RevenueCat management URL is used instead of a built link', () {
    final given = Uri.parse(
      'https://play.google.com/store/account/subscriptions?sku=divine_healing_monthly&package=com.divinehealing.app',
    );
    final message = PaymentRecovery.messageFor(
      status: pastDue,
      signal: StoreBillingSignal(managementUrl: given.toString(), store: 'play_store'),
      androidDevice: false,
      web: false,
    );
    expect(message!.destination.uri, given);
    expect(message.destination.target, RecoveryTarget.play);
  });

  test('an iPhone with a Play subscription is sent to Play, not the App Store',
      () {
    final message = PaymentRecovery.messageFor(
      status: pastDue,
      signal: const StoreBillingSignal(store: 'play_store_sandbox'),
      androidDevice: false,
      web: false,
    );
    expect(message!.destination.target, RecoveryTarget.play);
    expect(message.body, contains('Google Play'));
  });

  test('App Store subscribers get the Apple subscriptions page', () {
    final status = SubscriptionStatus(
      stripeStatus: 'past_due',
      trialEndsAt: null,
      currentPeriodEnd: DateTime.utc(2026, 12, 20),
      planName: 'Monthly',
      store: 'app_store',
    );
    final message = PaymentRecovery.messageFor(
      status: status,
      androidDevice: false,
      web: false,
    );
    expect(message!.destination.target, RecoveryTarget.appStore);
    expect(message.destination.uri, PaymentRecovery.appleSubscriptions);
    expect(message.body, contains('the App Store'));
  });

  test('Stripe and the web build email support instead of a mobile store', () {
    final stripe = SubscriptionStatus(
      stripeStatus: 'past_due',
      trialEndsAt: null,
      currentPeriodEnd: DateTime.utc(2026, 12, 20),
      planName: 'Monthly',
      store: 'stripe',
    );
    final message = PaymentRecovery.messageFor(
      status: stripe,
      androidDevice: true,
      web: false,
    );
    expect(message!.destination.target, RecoveryTarget.support);
    expect(message.destination.uri.scheme, 'mailto');
    expect(message.buttonLabel, 'Email support');
    expect(message.body, isNot(contains('Google Play')));

    final web = PaymentRecovery.messageFor(
      status: const SubscriptionStatus(
        stripeStatus: 'past_due',
        trialEndsAt: null,
        currentPeriodEnd: null,
        planName: null,
      ),
      androidDevice: false,
      web: true,
    );
    expect(web!.destination.target, RecoveryTarget.support);
  });

  test('gift, owner and reviewer rows are not a failed card', () {
    for (final store in ['gift', 'owner', 'review', 'promotional']) {
      final status = SubscriptionStatus(
        stripeStatus: 'past_due',
        trialEndsAt: null,
        currentPeriodEnd: null,
        planName: 'Annual',
        store: store,
      );
      expect(
        PaymentRecovery.messageFor(
          status: status,
          androidDevice: true,
          web: false,
        ),
        isNull,
        reason: store,
      );
    }
  });

  test('a healthy active subscription is not prompted', () {
    final status = SubscriptionStatus(
      stripeStatus: 'active',
      trialEndsAt: null,
      currentPeriodEnd: DateTime.utc(2027, 1, 1),
      planName: 'Annual',
      store: 'play_store',
    );
    expect(
      PaymentRecovery.shouldPrompt(status: status),
      isFalse,
    );
  });

  test('the banner impression is recorded once per surface per session', () {
    expect(
      PaymentRecoveryPrompt.recordShown(surface: 'banner', reason: 'past_due'),
      isTrue,
    );
    expect(
      PaymentRecoveryPrompt.recordShown(surface: 'banner', reason: 'past_due'),
      isFalse,
    );
    expect(
      PaymentRecoveryPrompt.recordShown(surface: 'profile', reason: 'past_due'),
      isTrue,
    );
  });

  test('the exit reminder only runs when a loaded offer includes a trial', () {
    expect(paywallShouldRemindTrial(null), isFalse);
    expect(paywallShouldRemindTrial(const []), isFalse);
    expect(
      paywallShouldRemindTrial(const [
        PlanOffer(annual: true, renewalPrice: r'$9', periodLabel: '/month'),
      ]),
      isFalse,
    );
    expect(
      paywallShouldRemindTrial(const [
        PlanOffer(
          annual: true,
          renewalPrice: r'$9',
          periodLabel: '/year',
          freeTrialLabel: '7-day free trial',
        ),
      ]),
      isTrue,
    );
    expect(
      paywallExitBody(trialLabel: '7-day free trial', storeName: 'Google Play'),
      contains('7-day free trial'),
    );
    expect(
      paywallExitBody(trialLabel: '7-day free trial', storeName: 'Google Play'),
      contains('Google Play'),
    );
  });

  test('RevenueCat account hold still names the Play product when the '
      'management URL is null', () {
    final info = CustomerInfo(
      EntitlementInfos(
        {
          'full_access': EntitlementInfo(
            'full_access',
            false,
            false,
            '2026-09-01T00:00:00Z',
            '2026-09-01T00:00:00Z',
            'divine_healing_monthly',
            false,
            store: Store.playStore,
            billingIssueDetectedAt: '2026-12-01T00:00:00Z',
          ),
        },
        const {},
      ),
      const {},
      const [],
      const ['divine_healing_monthly'],
      const [],
      '2026-09-01T00:00:00Z',
      'user',
      const {},
      '2026-12-13T00:00:00Z',
      subscriptionsByProductIdentifier: {
        'divine_healing_monthly': SubscriptionInfo(
          'divine_healing_monthly',
          '2026-09-01T00:00:00Z',
          false,
          false,
          false,
          store: Store.playStore,
          billingIssuesDetectedAt: '2026-12-01T00:00:00Z',
          gracePeriodExpiresDate: '2026-12-08T00:00:00Z',
        ),
      },
    );

    final signal = PurchasesService.describeBillingSignal(
      info,
      now: DateTime.utc(2026, 12, 13),
    );
    expect(signal, isNotNull);
    expect(signal!.store, 'play_store');
    expect(signal.billingIssueDetectedAt, isNotNull);
    expect(signal.managementUrl, isNull);
    expect(signal.productIdentifier, 'divine_healing_monthly');

    final status = SubscriptionStatus(
      stripeStatus: 'canceled',
      trialEndsAt: null,
      currentPeriodEnd: DateTime.utc(2026, 12, 8),
      planName: 'Monthly',
      store: 'play_store',
    );
    expect(
      PaymentRecovery.shouldPrompt(
        status: status,
        signal: signal,
        now: DateTime.utc(2026, 12, 13),
      ),
      isTrue,
    );
    final message = PaymentRecovery.messageFor(
      status: status,
      signal: signal,
      androidDevice: true,
      web: false,
      now: DateTime.utc(2026, 12, 13),
    );
    expect(message!.destination.uri.queryParameters['sku'],
        'divine_healing_monthly');
  });

  test('a grace-period subscription keeps the store management URL', () {
    final info = CustomerInfo(
      EntitlementInfos(
        {
          'full_access': EntitlementInfo(
            'full_access',
            true,
            true,
            '2026-12-01T00:00:00Z',
            '2026-12-01T00:00:00Z',
            'divine_healing_annual',
            false,
            store: Store.playStore,
            billingIssueDetectedAt: '2026-12-12T00:00:00Z',
          ),
        },
        {
          'full_access': EntitlementInfo(
            'full_access',
            true,
            true,
            '2026-12-01T00:00:00Z',
            '2026-12-01T00:00:00Z',
            'divine_healing_annual',
            false,
            store: Store.playStore,
            billingIssueDetectedAt: '2026-12-12T00:00:00Z',
          ),
        },
      ),
      const {},
      const ['divine_healing_annual'],
      const ['divine_healing_annual'],
      const [],
      '2026-09-01T00:00:00Z',
      'user',
      const {},
      '2026-12-13T00:00:00Z',
      managementURL:
          'https://play.google.com/store/account/subscriptions?sku=divine_healing_annual&package=com.divinehealing.app',
      subscriptionsByProductIdentifier: {
        'divine_healing_annual': SubscriptionInfo(
          'divine_healing_annual',
          '2026-12-01T00:00:00Z',
          false,
          true,
          false,
          store: Store.playStore,
          billingIssuesDetectedAt: '2026-12-12T00:00:00Z',
          gracePeriodExpiresDate: '2026-12-18T00:00:00Z',
          managementURL:
              'https://play.google.com/store/account/subscriptions?sku=divine_healing_annual&package=com.divinehealing.app',
        ),
      },
    );

    final signal = PurchasesService.describeBillingSignal(
      info,
      now: DateTime.utc(2026, 12, 13),
    );
    expect(signal!.gracePeriodExpiresAt, DateTime.parse('2026-12-18T00:00:00Z'));
    expect(signal.managementUrl, contains('divine_healing_annual'));
  });
}
