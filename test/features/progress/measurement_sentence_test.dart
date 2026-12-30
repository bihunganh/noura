import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress/application/measurement_sentence.dart';
import 'package:noura/features/progress/domain/progress.dart';

void main() {
  final today = ProgressDate.parse('2026-12-06');
  test('Chỉ nhận một số đo có ngày và đơn vị rõ', () {
    final weight = readMeasurement('Mình vừa cân được 70 ký rưỡi.', today);
    expect(weight.day, today);
    expect(weight.kind, ProgressMetricKind.weight);
    expect(weight.value.decimal, '70.50');
    expect(
      readMeasurement('Minh vua can duoc bay muoi ky ruoi', today),
      weight,
    );
    final waist = readMeasurement('Hôm nay vòng eo mình là 80 phân.', today);
    expect(waist.day, today);
    expect(waist.kind, ProgressMetricKind.waist);
    expect(waist.value.decimal, '80.00');
    expect(readMeasurement('hom nay eo minh la tam muoi cm', today), waist);
    expect(
      readMeasurement('Ghi cân nặng 70,5 kg ngày 05/12/2026', today).day.value,
      '2026-12-05',
    );
  });

  test('Từ chối câu hỏi, phủ định, dự định và câu mơ hồ', () {
    for (final input in [
      'Mình vừa cân được 70 ký rưỡi?',
      'Mình vừa cân được 70 ký rưỡi phải không',
      'Hôm nay mình không cân 70 kg',
      'Ngày mai mình sẽ cân 70 kg',
      'Hôm nay eo mình 80 kg',
      'Hôm nay mình nặng 80 cm',
      'Hôm nay mình nặng 70,2 kg rưỡi',
      'Hôm nay mình nặng 70 kg và eo 80 cm',
      'Hôm nay vòng eo mình là 80',
      'Hôm nay cân nặng 0 kg',
      'Vòng eo 80 cm',
      'Ghi cân nặng 70,5 kg ngày 07/12/2026',
      'Ghi cân nặng 70,5 kg ngày 05/12/2026?',
    ]) {
      expect(
        () => readMeasurement(input, today),
        throwsFormatException,
        reason: input,
      );
    }
  });
}
