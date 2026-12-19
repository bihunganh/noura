/// Display only. Exact decimal strings and civil dates avoid extra rounding
/// or a device time-zone conversion. Never use these for a command or export.
String reviewDate(String iso) => iso.split('-').reversed.join('/');

String reviewPeriod(String first, String last) => first == last
    ? reviewDate(first)
    : '${reviewDate(first)} – ${reviewDate(last)}';

String reviewDecimal(String exact) {
  final parts = exact.split('.');
  final integer = parts.first.replaceAllMapped(
    RegExp(r'\d(?=(\d{3})+$)'),
    (m) => '${m[0]}.',
  );
  return parts.length == 1 ? integer : '$integer,${parts.last}';
}

String reviewDetails(String generated) => generated
    .replaceAllMapped(
      RegExp(r'\b\d{4}-\d{2}-\d{2}\b'),
      (m) => reviewDate(m[0]!),
    )
    .replaceAllMapped(RegExp(r'\b\d+\.\d+\b'), (m) => reviewDecimal(m[0]!))
    .replaceAll(
      'Bám mục tiêu theo nhật ký (±10%)',
      'Ngày đạt mục tiêu trong khoảng ±10%',
    )
    .replaceAll(
      'Thiếu mục tiêu lịch sử tương ứng.',
      'Chưa tìm thấy mục tiêu cho các ngày này.',
    )
    .replaceAll(
      'Chỉ tính ngày đã qua có log và mục tiêu.',
      'Chỉ tính những ngày đã qua có cả nhật ký và mục tiêu.',
    )
    .replaceAll('Protein', 'Chất đạm')
    .replaceAll('có log', 'đã ghi nhật ký');
