import 'dart:io';
import 'dart:ui' as ui;

import 'package:divine_healing/features/billing/payment_recovery.dart';
import 'package:divine_healing/features/billing/payment_recovery_banner.dart';
import 'package:divine_healing/features/paywall/paywall_screen.dart';
import 'package:divine_healing/models/subscription_status.dart';
import 'package:divine_healing/providers/content_providers.dart';
import 'package:divine_healing/providers/subscription_providers.dart';
import 'package:divine_healing/services/purchases_service.dart';
import 'package:divine_healing/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(_loadFonts);

  tearDown(PaymentRecoveryPrompt.reset);

  testWidgets(
      'annual is the recommended plan, with the saving from store prices',
      (tester) async {
    await _onAndroid(() async {
      await _pumpPaywall(tester, offers: _storeOffers());

      expect(find.text('RECOMMENDED'), findsOneWidget);
      expect(find.text('Save 34% compared with monthly'), findsOneWidget);
      expect(
        find.text(r'CA$6.25/mo after the trial, billed yearly'),
        findsOneWidget,
      );
      expect(find.text('Try free for 7 days, cancel anytime'), findsOneWidget);
      expect(find.text('ANNUAL'), findsOneWidget);
      expect(find.text('MONTHLY'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('RECOMMENDED')).dy,
        lessThan(tester.getTopLeft(find.text('MONTHLY')).dy),
      );
      expect(
        find.widgetWithText(ElevatedButton, 'Start 7-day free trial'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(OutlinedButton, 'Start 7-day free trial'),
        findsOneWidget,
      );
      expect(find.textContaining('nothing to pay'), findsOneWidget);
      expect(find.textContaining('Google Play'), findsWidgets);

      await _shot(tester, 'paywall');
    });
  });

  testWidgets('closing reminds them the trial is free, and no thanks leaves',
      (tester) async {
    await _onAndroid(() async {
      await _pumpPaywall(tester, offers: _storeOffers());
      await tester.tap(find.byKey(const Key('paywall-maybe-later')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Before you go'), findsOneWidget);
      expect(find.textContaining('costs nothing today'), findsOneWidget);
      expect(find.text('Start free trial'), findsOneWidget);
      await _shot(tester, 'paywall_exit');

      await tester.tap(find.byKey(const Key('paywall-exit-decline')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('home-screen'), findsOneWidget);
      expect(find.text('Before you go'), findsNothing);
    });
  });

  testWidgets('a past-due subscriber sees the payment message, not a new trial',
      (tester) async {
    await _onAndroid(() async {
      await _pumpPaywall(
        tester,
        offers: _storeOffers(),
        status: SubscriptionStatus(
          stripeStatus: 'past_due',
          trialEndsAt: null,
          currentPeriodEnd: DateTime.utc(2026, 12, 20),
          planName: 'Monthly',
          store: 'play_store',
        ),
      );

      expect(find.text("We couldn't take your payment"), findsOneWidget);
      expect(find.text('Update payment method'), findsOneWidget);
      expect(find.textContaining('stay open'), findsOneWidget);
      expect(find.text('RECOMMENDED'), findsNothing);
      expect(find.text('Start your 7-day free trial'), findsNothing);
      await _shot(tester, 'payment_recovery');
    });
  });

  testWidgets('the banner is dismissible and does not cover the page',
      (tester) async {
    await _onAndroid(() async {
      final message = PaymentRecovery.messageFor(
        status: SubscriptionStatus(
          stripeStatus: 'past_due',
          trialEndsAt: null,
          currentPeriodEnd: DateTime.utc(2026, 12, 20),
          planName: 'Annual',
          store: 'play_store',
        ),
        androidDevice: true,
        web: false,
      )!;
      var dismissed = false;

      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        RepaintBoundary(
          key: const Key('shot'),
          child: MaterialApp(
            theme: buildDivineHealingTheme(),
            home: Scaffold(
              body: Column(
                children: [
                  PaymentRecoveryBanner(
                    message: message,
                    reason: 'past_due',
                    onDismiss: () => dismissed = true,
                    onOpenFailed: () {},
                  ),
                  const Expanded(
                    child: Center(child: Text('Home is still here')),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Home is still here'), findsOneWidget);
      expect(find.text('Update payment method'), findsOneWidget);
      await _shot(tester, 'payment_recovery_banner');

      await tester.tap(find.byKey(const Key('payment-recovery-dismiss')));
      expect(dismissed, isTrue);
    });
  });
}

/// The test binding checks that [debugDefaultTargetPlatformOverride] is back
/// to null when the test callback returns, which is before tearDown.
Future<void> _onAndroid(Future<void> Function() body) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.android;
  try {
    await body();
  } finally {
    debugDefaultTargetPlatformOverride = null;
  }
}

Future<void> _pumpPaywall(
  WidgetTester tester, {
  required List<PlanOffer> offers,
  SubscriptionStatus? status,
}) async {
  tester.view.physicalSize = const Size(390, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final router = GoRouter(
    initialLocation: '/paywall',
    routes: [
      GoRoute(
        path: '/paywall',
        builder: (_, __) => const PaywallScreen(source: 'test'),
      ),
      GoRoute(
        path: '/',
        builder: (_, __) => const Scaffold(body: Text('home-screen')),
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sessionCountProvider.overrideWith((ref) => 23),
        storePlanOffersProvider.overrideWith((ref) async => offers),
        if (status != null)
          subscriptionStatusProvider.overrideWith((ref) async => status),
        billingSignalProvider.overrideWith((ref) async => null),
      ],
      child: RepaintBoundary(
        key: const Key('shot'),
        child: MaterialApp.router(
          theme: buildDivineHealingTheme(),
          routerConfig: router,
        ),
      ),
    ),
  );
  // A bounded pump. pumpAndSettle never returns while a progress indicator
  // is on screen, and the first frame is that indicator.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

List<PlanOffer> _storeOffers() {
  return [
    PurchasesService.describeProduct(
      identifier: 'divine_healing_annual',
      priceString: r'CA$149.99',
      currencyCode: 'CAD',
      option: _option(
        productId: 'divine_healing_annual',
        free: _phase(r'CA$0.00', 0, const Period(PeriodUnit.day, 7, 'P7D'),
            cycles: 1),
        intro: _phase(
          r'CA$74.99',
          74990000,
          const Period(PeriodUnit.year, 1, 'P1Y'),
          cycles: 2,
          currency: 'CAD',
        ),
        full: _phase(
          r'CA$149.99',
          149990000,
          const Period(PeriodUnit.year, 1, 'P1Y'),
          currency: 'CAD',
        ),
      ),
    ),
    PurchasesService.describeProduct(
      identifier: 'divine_healing_monthly',
      priceString: r'CA$18.99',
      currencyCode: 'CAD',
      option: _option(
        productId: 'divine_healing_monthly',
        free: _phase(r'CA$0.00', 0, const Period(PeriodUnit.day, 7, 'P7D'),
            cycles: 1),
        intro: _phase(
          r'CA$9.49',
          9490000,
          const Period(PeriodUnit.month, 1, 'P1M'),
          cycles: 12,
          currency: 'CAD',
        ),
        full: _phase(
          r'CA$18.99',
          18990000,
          const Period(PeriodUnit.month, 1, 'P1M'),
          currency: 'CAD',
        ),
      ),
    ),
  ];
}

SubscriptionOption _option({
  required String productId,
  required PricingPhase full,
  PricingPhase? free,
  PricingPhase? intro,
}) {
  return SubscriptionOption(
    'base:trial7d-then-half',
    '$productId:base',
    productId,
    [if (free != null) free, if (intro != null) intro, full],
    const [],
    false,
    full.billingPeriod,
    false,
    full,
    free,
    intro,
    null,
    null,
  );
}

PricingPhase _phase(
  String formatted,
  int micros,
  Period? period, {
  int? cycles,
  String currency = 'USD',
}) {
  return PricingPhase(
    period,
    cycles == null || cycles == 0
        ? RecurrenceMode.infiniteRecurring
        : RecurrenceMode.finiteRecurring,
    cycles,
    Price(formatted, micros, currency),
    micros == 0
        ? OfferPaymentMode.freeTrial
        : OfferPaymentMode.discountedRecurringPayment,
  );
}

Future<void> _loadFonts() async {
  final families = {
    'Nunito': 'assets/fonts/Nunito-Variable.ttf',
    'Playfair Display': 'assets/fonts/PlayfairDisplay-Variable.ttf',
    'Inter': 'assets/fonts/Inter-Variable.ttf',
  };
  for (final entry in families.entries) {
    final loader = FontLoader(entry.key)..addFont(rootBundle.load(entry.value));
    await loader.load();
  }
  final flutterRoot = Platform.environment['FLUTTER_ROOT'] ??
      '${Platform.environment['HOME']}/sdk/flutter';
  final icons = File(
    '$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
  if (icons.existsSync()) {
    final loader = FontLoader('MaterialIcons')
      ..addFont(
          icons.readAsBytes().then((bytes) => ByteData.sublistView(bytes)));
    await loader.load();
  }
}

Future<void> _shot(WidgetTester tester, String name) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const Key('shot')),
  );
  // toImage completes on the real event loop. The test binding's fake async
  // never delivers that, so the call hangs unless it is run outside the zone.
  try {
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 1);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) return;
      final dir = Directory('/opt/cursor/artifacts');
      if (!dir.existsSync()) dir.createSync(recursive: true);
      File('${dir.path}/$name.png')
          .writeAsBytesSync(bytes.buffer.asUint8List());
    });
  } catch (_) {
    // A missing screenshot directory must not fail the suite. The assertions
    // above are what the test is for.
  }
}
