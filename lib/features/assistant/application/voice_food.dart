import '../../food_logging/domain/food_diary.dart';
import '../domain/assistant_action.dart';
import 'review_assistant.dart';

// Canonical spoken integers only, in the explicit quantity and meal slots.
// Keep the actual transcript editable. Never rewrite food names or infer units.
const _digits = [
  'không',
  'một',
  'hai',
  'ba',
  'bốn',
  'năm',
  'sáu',
  'bảy',
  'tám',
  'chín',
];

String _spoken(int n) {
  if (n < 10) return _digits[n];
  if (n < 100) {
    final tens = n ~/ 10, rest = n % 10;
    final start = tens == 1 ? 'mười' : '${_digits[tens]} mươi';
    if (rest == 0) return start;
    final unit = rest == 5
        ? 'lăm'
        : rest == 1 && tens > 1
        ? 'mốt'
        : _digits[rest];
    return '$start $unit';
  }
  final rest = n % 100;
  final start = '${_digits[n ~/ 100]} trăm';
  if (rest == 0) return start;
  return rest < 10 ? '$start linh ${_digits[rest]}' : '$start ${_spoken(rest)}';
}

final _quantities = {for (var i = 1; i <= 999; i++) _spoken(i): i};

String _spokenSlots(String original) {
  var s = original.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  if (s.length > 500) return s;
  final amount = RegExp(
    r'^(\S+) ([a-zà-ỹ ]{1,64}) (gam|gram|g) ',
  ).firstMatch(s);
  if (amount != null) {
    final words = amount[2]!.replaceFirst(' trăm lẻ ', ' trăm linh ');
    final number = _quantities[words];
    if (number != null) {
      s = '${amount[1]} $number ${amount[3]} ${s.substring(amount.end)}';
    }
  }
  return s.replaceFirstMapped(
    RegExp(
      r' (bữa (?:số )?)(một|hai|ba|bốn|năm|sáu|bảy|tám) (hôm (?:nay|qua))[.!?]?$',
    ),
    (m) => ' ${m[1]}${_digits.indexOf(m[2]!)} ${m[3]}',
  );
}

/// Output is a search request, never a food match or a confirmation.
final class FoodTranscript {
  const FoodTranscript(this.message, [this.input]);

  final String message;
  final FoodInput? input;

  /// Never replace the displayed transcript in place. Only offer explicit
  /// numeric slots on an otherwise unambiguous single-food request.
  static String? digitSuggestion(String original, DateTime today) {
    final candidate = _spokenSlots(original);
    if (candidate ==
        original.toLowerCase().trim().replaceAll(RegExp(r'\s+'), ' ')) {
      return null;
    }
    final before = parse(original, today).input;
    final after = parse(candidate, today).input;
    if (before == null ||
        after == null ||
        before.day != after.day ||
        before.query != after.query ||
        before.meal != after.meal ||
        before.grams.decimal != after.grams.decimal) {
      return null;
    }
    return candidate;
  }

  static FoodTranscript parse(
    String original,
    DateTime today, {
    int? chosenMeal,
  }) {
    if (original.contains('?') ||
        RegExp(
          r'\b(khong (ghi|an)|chua an|dung ghi|se an|dinh an|ngay mai)\b',
        ).hasMatch(foldVietnamese(original))) {
      return const FoodTranscript(
        'Hãy kiểm tra lại món đã ăn. Chưa ghi nhật ký.',
      );
    }
    if (original.length > 500 || original.contains('[unk]')) {
      return const FoodTranscript(
        'Có từ chưa nghe rõ. Hãy sửa câu trước khi phân tích.',
      );
    }
    final text = foldVietnamese(
      _spokenSlots(original),
    ).replaceFirst(RegExp(r'[.!?]$'), '');
    if (text.length > 500 || !RegExp(r'^(them|ghi|nhap) ').hasMatch(text)) {
      return const FoodTranscript('Hãy nói tên món, lượng ăn, bữa và ngày.');
    }
    if (RegExp(r'\b(va|voi|kem|cong|roi|hoac)\b|[+;]|,(?!\d)').hasMatch(text)) {
      return const FoodTranscript('Mỗi lần chỉ nhập một món.');
    }
    if (text.contains('ngay mai')) {
      return const FoodTranscript('Không thể ghi ngày tương lai.');
    }
    final match = RegExp(
      r'^(?:them|ghi|nhap) (\d+(?:[.,]\d+)?) *(?:gram|gam|g) (.+)$',
    ).firstMatch(text);
    if (match == null) {
      return const FoodTranscript(
        'Hãy nhập lượng bằng gram, không tự quy đổi khẩu phần.',
      );
    }
    final quantity = match[1]!.replaceAll(',', '.');
    final suffix = RegExp(
      r' (?:vao )?bua (?:so )?([1-8]|phu|sang|trua|toi) (hom nay|hom qua)$',
    ).firstMatch(match[2]!);
    if (suffix == null) {
      return const FoodTranscript(
        'Thêm tên bữa và ngày, ví dụ “bữa trưa hôm nay”.',
      );
    }
    final query = match[2]!.substring(0, suffix.start).trim();
    if (!RegExp(r'^[a-z ]+$').hasMatch(query) ||
        RegExp(
          r'\b(bua|gram|gam|hom|ngay|them|xoa|khong ghi)\b',
        ).hasMatch(query)) {
      return const FoodTranscript('Kiểm tra tên một món, ngày và bữa.');
    }
    final day = DateTime.utc(
      today.year,
      today.month,
      today.day - (suffix[2] == 'hom qua' ? 1 : 0),
    );
    try {
      final named = const {'sang', 'trua', 'toi'}.contains(suffix[1]);
      final resolved = const {'sang': 1, 'trua': 2, 'toi': 3}[suffix[1]];
      if (chosenMeal != null && (!named || resolved != chosenMeal)) {
        return const FoodTranscript(
          'Bữa đã chọn khác với câu nhập. Hãy sửa lại tên bữa.',
        );
      }
      final input = FoodInput(
        query: query,
        quantity: quantity,
        day: diaryDate(day),
        today: today,
        meal: named
            ? resolved
            : suffix[1] == 'phu'
            ? null
            : int.parse(suffix[1]!),
      );
      return FoodTranscript(
        'Hãy chọn đúng món và trạng thái chế biến từ danh mục.',
        input,
      );
    } on FormatException {
      return const FoodTranscript(
        'Kiểm tra số gram, tối đa 5.000 g và 4 số lẻ.',
      );
    }
  }
}
