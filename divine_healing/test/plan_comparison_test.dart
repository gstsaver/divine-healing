import 'package:divine_healing/features/paywall/plan_comparison.dart';
import 'package:divine_healing/services/purchases_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('annual intro is the per-month equivalent and the saving versus monthly',
      () {
    final comparison = PlanComparison.of(
      annual: _offer(
        annual: true,
        renewal: r'CA$149.99',
        renewalMicros: 149990000,
        intro: r'CA$74.99',
        introMicros: 74990000,
      ),
      monthly: _offer(
        annual: false,
        renewal: r'CA$18.99',
        renewalMicros: 18990000,
        intro: r'CA$9.49',
        introMicros: 9490000,
      ),
    );

    expect(comparison, isNotNull);
    expect(comparison!.duringIntro, isTrue);
    expect(comparison.percentSaved, 34);
    expect(comparison.perMonthLabel, r'CA$6.25');
    expect(comparison.savingsLine, 'Save 34% compared with monthly');
    expect(
      comparison.equivalentLine,
      r'Equivalent to CA$6.25/month after the trial',
    );
  });

  test('without a discount the comparison uses the renewal prices', () {
    final comparison = PlanComparison.of(
      annual: _offer(
        annual: true,
        renewal: r'CA$149.99',
        renewalMicros: 149990000,
      ),
      monthly: _offer(
        annual: false,
        renewal: r'CA$18.99',
        renewalMicros: 18990000,
      ),
    );

    expect(comparison, isNotNull);
    expect(comparison!.duringIntro, isFalse);
    expect(comparison.percentSaved, 34);
    expect(comparison.perMonthLabel, r'CA$12.50');
    expect(
      comparison.equivalentLine,
      r'Equivalent to CA$12.50/month, billed annually',
    );
  });

  test('a European store price keeps the comma and the trailing symbol', () {
    expect(formatLikeStorePrice('74,99 €', 6250000), '6,25 €');
  });

  test('different currencies are not compared', () {
    final comparison = PlanComparison.of(
      annual: _offer(
        annual: true,
        renewal: r'CA$149.99',
        renewalMicros: 149990000,
        currency: 'CAD',
      ),
      monthly: _offer(
        annual: false,
        renewal: r'$13.99',
        renewalMicros: 13990000,
        currency: 'USD',
      ),
    );
    expect(comparison, isNull);
  });

  test('an annual plan that costs more than a year of monthly is not a saving',
      () {
    final comparison = PlanComparison.of(
      annual: _offer(
        annual: true,
        renewal: r'$240.00',
        renewalMicros: 240000000,
      ),
      monthly: _offer(
        annual: false,
        renewal: r'$10.00',
        renewalMicros: 10000000,
      ),
    );
    expect(comparison, isNull);
  });

  test('missing amounts produce no comparison', () {
    final comparison = PlanComparison.of(
      annual: _offer(annual: true, renewal: r'$104.99'),
      monthly: _offer(
        annual: false,
        renewal: r'$13.99',
        renewalMicros: 13990000,
      ),
    );
    expect(comparison, isNull);
  });
}

PlanOffer _offer({
  required bool annual,
  required String renewal,
  int? renewalMicros,
  String? intro,
  int? introMicros,
  String? currency,
}) {
  return PlanOffer(
    annual: annual,
    renewalPrice: renewal,
    periodLabel: annual ? '/year' : '/month',
    renewalAmountMicros: renewalMicros,
    introPrice: intro,
    introAmountMicros: introMicros,
    currencyCode: currency,
    freeTrialLabel: '7-day free trial',
    percentOff: intro == null ? null : 50,
  );
}
