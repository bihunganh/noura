import '../domain/progress_review.dart';

/// D5 approved 10/12/2026: half-up to two places, text only.
/// Average text is rounded directly from the exact numerator/denominator,
/// never from the four-place diagnostic average (which could double-round).
extension ReviewNutritionFormatting on ReviewNutrition {
  Map<String, String> get totalText => {
    for (final e in totals.values.entries) e.key: _twoPlaces(e.value.units, 1),
  };

  Map<String, String>? get averageText => loggedDays == 0
      ? null
      : {
          for (final e in totals.values.entries)
            e.key: _twoPlaces(e.value.units, loggedDays),
        };
}

String _twoPlaces(BigInt units, int count) {
  // Stored units are ten-thousandths; the display unit is one hundredth.
  final divisor = BigInt.from(100) * BigInt.from(count);
  final rounded = (units * BigInt.two + divisor) ~/ (divisor * BigInt.two);
  return '${rounded ~/ BigInt.from(100)}.'
      '${(rounded % BigInt.from(100)).toString().padLeft(2, '0')}';
}
