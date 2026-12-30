import '../../assistant/application/module_text.dart';
import '../../assistant/application/vietnamese_draft.dart';
import '../domain/progress.dart';

/// A single local form suggestion, never a writer command. All words must be
/// accounted for, including the date, unit and kind of measurement.
typedef MeasurementSuggestion = ({
  ProgressDate day,
  ProgressMetricKind kind,
  ProgressValue value,
});

MeasurementSuggestion readMeasurement(String raw, ProgressDate today) {
  const unclear = FormatException(
    'Hãy ghi một số đo đã thực hiện, kèm đơn vị kg hoặc cm.',
  );
  if (raw.length > 160 || raw.contains('?')) throw unclear;
  final text = normalizeVietnameseDraft(raw).replaceFirst(RegExp(r'[.!]$'), '');
  if (text.contains('/')) {
    try {
      final old = parseWeightSentence(raw);
      if (old.day.compareTo(today) > 0) throw unclear;
      return (day: old.day, kind: ProgressMetricKind.weight, value: old.weight);
    } on FormatException {
      throw const FormatException(
        'Kiểm tra lại ngày đo và cân nặng. Với vòng eo ngày khác, hãy chọn ngày trong biểu mẫu.',
      );
    }
  }
  final match = RegExp(
    r'^(?:hom nay )?(?:(?:minh|toi|em) )?(?:vua )?'
    r'(can(?: nang)?|nang|(?:do )?(?:vong )?eo)'
    r'(?: (?:cua )?(?:minh|toi|em))?(?: la| duoc)? '
    r'(\d+(?:[.,]\d{1,2})?) *(kg|ky|ki|cm|phan)( ruoi)?$',
  ).firstMatch(text);
  if (match == null) throw unclear;
  final waist = match[1]!.endsWith('eo');
  final cm = const {'phan', 'cm'}.contains(match[3]);
  if (waist != cm) {
    throw FormatException(
      waist ? 'Vòng eo của bạn là bao nhiêu cm?' : 'Bạn cân được bao nhiêu kg?',
    );
  }
  if (!RegExp(r'\b(?:hom nay|vua)\b').hasMatch(text)) {
    throw const FormatException(
      'Bạn đo ngày nào? Nếu vừa đo, thêm “hôm nay” vào đầu câu.',
    );
  }
  var number = match[2]!.replaceAll(',', '.');
  if (match[4] != null) {
    if (number.contains('.')) throw unclear;
    number += '.5';
  }
  return (
    day: today,
    kind: waist ? ProgressMetricKind.waist : ProgressMetricKind.weight,
    value: ProgressValue.parse(number),
  );
}
