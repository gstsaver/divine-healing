import 'package:divine_healing/services/purchases_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

void main() {
  test('a trial period is a confirmed trial, not a paid start', () {
    expect(
      PurchasesService.startedAsTrial(
        _info(PeriodType.trial),
        offeredTrial: true,
      ),
      isTrue,
    );
  });

  test('a normal period is a paid start even if a trial was offered', () {
    expect(
      PurchasesService.startedAsTrial(
        _info(PeriodType.normal),
        offeredTrial: true,
      ),
      isFalse,
    );
  });

  test('a paid introductory period is not a free trial', () {
    expect(
      PurchasesService.startedAsTrial(
        _info(PeriodType.intro),
        offeredTrial: true,
      ),
      isFalse,
    );
  });

  test('an unknown period falls back to whether a trial was offered', () {
    expect(
      PurchasesService.startedAsTrial(
        _info(PeriodType.unknown),
        offeredTrial: true,
      ),
      isTrue,
    );
    expect(
      PurchasesService.startedAsTrial(
        _info(PeriodType.unknown),
        offeredTrial: false,
      ),
      isFalse,
    );
  });
}

CustomerInfo _info(PeriodType periodType) {
  final entitlement = EntitlementInfo(
    PurchasesService.entitlement,
    true,
    true,
    '2026-01-01T00:00:00Z',
    '2026-01-01T00:00:00Z',
    'divine_healing_annual',
    false,
    periodType: periodType,
    expirationDate: '2026-01-08T00:00:00Z',
  );
  return CustomerInfo(
    EntitlementInfos(
      {PurchasesService.entitlement: entitlement},
      {PurchasesService.entitlement: entitlement},
    ),
    const {},
    const [],
    const [],
    const [],
    '2026-01-01T00:00:00Z',
    'anon',
    const {},
    '2026-01-01T00:00:00Z',
  );
}
