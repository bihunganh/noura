import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/food_logging/domain/food_diary.dart';

void main() {
  test('half-up display uses exact units and preserves stored precision', () {
    for (final entry in {
      '0.0499': '0.0',
      '0.0500': '0.1',
      '1850.0499': '1850.0',
      '1850.0500': '1850.1',
      '1850.0501': '1850.1',
      '1999.9500': '2000.0',
      '2000.0500': '2000.1',
      '2099.9500': '2100.0',
      '2100.0500': '2100.1',
      '9999999999999.9500': '10000000000000.0',
    }.entries) {
      final value = FoodAmount.parse(entry.key);
      expect(value.display(1), entry.value, reason: entry.key);
      expect(value.decimal, entry.key);
    }
    final value = FoodAmount.parse('10.5050');
    expect(value.display(0), '11');
    expect(value.display(2), '10.51');
    expect(value.display(4), '10.5050');
    expect(value.display(5), '10.50500');
  });
}
