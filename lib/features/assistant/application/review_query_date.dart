import '../../progress/domain/progress.dart';

/// A date expression may narrow the interpretation, never silently broaden it.
/// Relative dates follow the M1 diary calendar only.
String? matchReviewDates(String folded, ProgressRange range, DateTime today) {
  final start = range.start.value, end = range.end.value;
  final relative = RegExp(
    r'\b(hom nay|hom qua|7 ngay (?:gan day|gan nhat|qua))\b',
  ).allMatches(folded).toList();
  if (relative.isNotEmpty) {
    if (relative.length != 1 ||
        !RegExp(
          r'\b(kcal|calo|protein|dam|carb|fat|an|dinh duong|log)\b',
        ).hasMatch(folded) ||
        RegExp(
          r'\b(tap|buoi|hiep|pr|kg|can nang|vong eo|anh|tien trinh|so sanh|phan tich|du lieu|tong ket|danh gia)\b',
        ).hasMatch(folded)) {
      return null;
    }
    final phrase = relative.single[0]!;
    String day(int offset) => DateTime.utc(
      today.year,
      today.month,
      today.day - offset,
    ).toIso8601String().split('T').first;
    final last = phrase == 'hom qua' ? 1 : 0;
    if (start != day(phrase.startsWith('7 ') ? 6 : last) || end != day(last)) {
      return null;
    }
    return folded.replaceRange(relative.single.start, relative.single.end, ' ');
  }
  if (!folded.contains('/')) return folded;
  final dates = RegExp(
    r'\b(\d{1,2})/(\d{1,2})(?:/(\d{4}))?\b',
  ).allMatches(folded).toList();
  if (dates.isEmpty || dates.length > 2) return null;
  bool matches(RegExpMatch d, String day) {
    if (d[3] == null && start.substring(0, 4) != end.substring(0, 4)) {
      return false;
    }
    final year = d[3] ?? start.substring(0, 4);
    return [year, d[2]!.padLeft(2, '0'), d[1]!.padLeft(2, '0')].join('-') ==
        day;
  }

  if (!matches(dates.first, start) || !matches(dates.last, end)) return null;
  if (dates.length == 2 &&
      !{
        'den',
        'toi',
        '-',
        '→',
      }.contains(folded.substring(dates.first.end, dates.last.start).trim())) {
    return null;
  }
  var rest = folded;
  for (final d in dates.reversed) {
    rest = rest.replaceRange(d.start, d.end, ' ');
  }
  if (rest.contains('/')) return null;
  return rest;
}

/// Only a single, explicit metric on an in-range civil date. Never use a
/// neighbouring metric or a year inferred across a New Year boundary.
({ProgressDate date, bool weight})? metricPoint(
  String folded,
  ProgressRange range,
) {
  final match = RegExp(
    r'^(?:cho (?:toi|minh) xem )?(can nang|vong eo)(?: cua (?:toi|minh))? (?:vao )?(?:ngay )?(\d{1,2})/(\d{1,2})(?:/(\d{4}))?(?: (?:la )?bao nhieu(?: (?:kg|cm))?)?[?.!]?$',
  ).firstMatch(folded);
  if (match == null) return null;
  final first = range.start.value.substring(0, 4);
  if (match[4] == null && first != range.end.value.substring(0, 4)) return null;
  if (match[1] == 'can nang' && folded.contains(' cm') ||
      match[1] == 'vong eo' && folded.contains(' kg')) {
    return null;
  }
  try {
    final date = ProgressDate.parse(
      [
        match[4] ?? first,
        match[3]!.padLeft(2, '0'),
        match[2]!.padLeft(2, '0'),
      ].join('-'),
    );
    if (range.contains(date)) {
      return (date: date, weight: match[1] == 'can nang');
    }
  } on FormatException {
    return null;
  }
  return null;
}
