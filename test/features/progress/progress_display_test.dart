import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress/presentation/widgets/progress_display.dart';

void main() {
  test(
    'civil dates display without converting timezone or changing the key',
    () {
      final day = ProgressDate.parse('2024-02-29');
      expect(day.displayDay, '29/02/2024');
      expect(day.value, '2024-02-29');
    },
  );

  test('only the date range suffix changes in a user-named phase', () {
    const name = 'Mốc 2026-12-03 · 72.25 kg';
    expect(
      progressSummaryDisplay('$name · 2026-12-04 – 2026-12-10'),
      '$name · 04/12/2026 – 10/12/2026',
    );
    expect(progressSummaryDisplay(name), name);
  });

  test('missing measurements remain missing in previews and recovery', () {
    expect(
      progressSummaryDisplay('2026-12-03 · Chưa có kg · 79.10 cm'),
      '03/12/2026 · Chưa có cân nặng · 79,10 cm',
    );
    expect(
      progressSummaryDisplay('2026-12-03 · 65.05 kg · Không ghi vòng eo'),
      '03/12/2026 · 65,05 kg · Không ghi vòng eo',
    );
  });
}
