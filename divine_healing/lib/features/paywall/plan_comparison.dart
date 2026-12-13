import '../../services/purchases_service.dart';

/// Annual versus monthly, from the prices the store actually returned.
///
/// Nothing here is a fixed CAD figure. Both amounts are the micro-units on
/// the [PlanOffer], and the per-month label keeps the currency symbol and
/// the decimal separator of the store's own price string.
class PlanComparison {
  const PlanComparison({
    required this.percentSaved,
    required this.perMonthLabel,
    required this.duringIntro,
  });

  /// Whole percent cheaper than paying monthly for a year. 34 means 34%.
  final int percentSaved;

  /// Annual price divided by 12, formatted like the store price it came from.
  final String perMonthLabel;

  /// True when both plans were compared at their discounted phase — the
  /// price after the trial — rather than at the later full renewal.
  final bool duringIntro;

  String get savingsLine => 'Save $percentSaved% compared with monthly';

  String get equivalentLine => duringIntro
      ? 'Equivalent to $perMonthLabel/month after the trial'
      : 'Equivalent to $perMonthLabel/month, billed annually';

  /// Null when a comparison would be misleading: a missing amount, two
  /// different currencies, or an annual plan that does not cost less.
  static PlanComparison? of({
    required PlanOffer annual,
    required PlanOffer monthly,
  }) {
    if (!annual.annual || monthly.annual) return null;
    if (_currencyClash(annual.currencyCode, monthly.currencyCode)) return null;

    final intro = _discounted(annual) && _discounted(monthly);
    final annualMicros =
        intro ? annual.introAmountMicros : annual.renewalAmountMicros;
    final monthlyMicros =
        intro ? monthly.introAmountMicros : monthly.renewalAmountMicros;
    if (annualMicros == null || monthlyMicros == null) return null;
    if (annualMicros <= 0 || monthlyMicros <= 0) return null;

    final yearOfMonthly = monthlyMicros * 12;
    if (annualMicros >= yearOfMonthly) return null;
    final percent =
        ((yearOfMonthly - annualMicros) / yearOfMonthly * 100).round();
    if (percent <= 0) return null;

    final sample = intro
        ? (annual.introPrice ?? annual.renewalPrice)
        : annual.renewalPrice;
    final perMonth =
        formatLikeStorePrice(sample, _perMonthMicros(annualMicros, sample));
    return PlanComparison(
      percentSaved: percent,
      perMonthLabel: perMonth,
      duringIntro: intro,
    );
  }
}

bool _currencyClash(String? a, String? b) =>
    a != null && a.isNotEmpty && b != null && b.isNotEmpty && a != b;

/// A real discount: an intro price the store returned that is below renewal.
bool _discounted(PlanOffer offer) {
  final intro = offer.introAmountMicros;
  final renewal = offer.renewalAmountMicros;
  return offer.hasDiscount &&
      intro != null &&
      renewal != null &&
      intro > 0 &&
      intro < renewal;
}

/// [micros] written in the same shape as [sample], which is a store price
/// such as `CA$149.99`, `$104.99` or `149,99 €`.
///
/// The numeric token is replaced and the currency symbol stays where the
/// store put it. Rounding follows the sample's decimal places, so a
/// two-decimal price stays in cents and a whole-yen price stays whole.
String formatLikeStorePrice(String sample, int micros) {
  final match = RegExp(r'\d[\d.,]*').firstMatch(sample);
  if (match == null) {
    return (micros / 1000000).toStringAsFixed(2);
  }
  final token = match.group(0)!;
  final commaDecimal = _commaIsDecimal(token);
  final places = _decimalPlaces(token, commaDecimal);
  final number = _formatMinor(micros, places, commaDecimal);
  return sample.replaceFirst(token, number);
}

int _perMonthMicros(int annualMicros, String sample) {
  final match = RegExp(r'\d[\d.,]*').firstMatch(sample);
  final token = match?.group(0) ?? '';
  final commaDecimal = _commaIsDecimal(token);
  final places = _decimalPlaces(token, commaDecimal);
  final minorUnit = _pow10(6 - places);
  final minor = (annualMicros / minorUnit / 12).round();
  return minor * minorUnit;
}

bool _commaIsDecimal(String token) {
  final lastComma = token.lastIndexOf(',');
  final lastDot = token.lastIndexOf('.');
  if (lastComma == -1 || lastComma < lastDot) return false;
  final after = token.length - lastComma - 1;
  return after > 0 && after <= 2;
}

int _decimalPlaces(String token, bool commaDecimal) {
  if (token.isEmpty) return 2;
  if (commaDecimal) {
    return token.length - token.lastIndexOf(',') - 1;
  }
  final dot = token.lastIndexOf('.');
  if (dot == -1) return 0;
  // "1.499" with no comma is a thousands group, not three decimal places.
  if (RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(token)) return 0;
  return token.length - dot - 1;
}

String _formatMinor(int micros, int places, bool commaDecimal) {
  final minorUnit = _pow10(6 - places);
  final minor = (micros / minorUnit).round();
  if (places <= 0) return '$minor';
  final scale = _pow10(places);
  final whole = minor ~/ scale;
  final frac = minor.abs() % scale;
  final sep = commaDecimal ? ',' : '.';
  return '$whole$sep${frac.toString().padLeft(places, '0')}';
}

int _pow10(int n) {
  var v = 1;
  for (var i = 0; i < n; i++) {
    v *= 10;
  }
  return v;
}
