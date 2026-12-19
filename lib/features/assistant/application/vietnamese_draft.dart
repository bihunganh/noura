import 'review_assistant.dart' show foldVietnamese;

/// Produces a matching string only. Keep the original transcript for editing.
/// A line break separates requests, even when the speaker omitted punctuation.
String normalizeVietnameseDraft(String raw) {
  final input = raw.trim().toLowerCase().replaceAllMapped(
    RegExp(r'\s+'),
    (m) => m[0]!.contains(_lineBreak) ? '; ' : ' ',
  );
  final tokens = _token.allMatches(input).toList();
  final words = [for (final m in tokens) m[0]!];
  final output = StringBuffer();
  var start = 0;
  final folded = <String, String>{};
  String context(int i) => i < 0 || i >= words.length
      ? ''
      : folded.putIfAbsent(words[i], () => foldVietnamese(words[i]));
  for (var i = 0; i < words.length;) {
    final before = context(i - 1);
    final word = words[i];
    // "Chín" can mean cooked or ripe. Keep that adjective on the
    // preceding food even when another amount immediately follows it.
    final cooked =
        (word == 'chín' || word == 'chin') &&
        const {
          'chuoi',
          'trung',
          'com',
          'nuong',
          'luoc',
          'hap',
          'xao',
          'ga',
          'thit',
          'ca',
          'bo',
          'nau',
          'da',
          'chua',
          'xoai',
          'du',
          'mam',
          'rau',
          'tom',
          'khoai',
          'gao',
          'chin',
        }.contains(before);
    if (!_numeric(word) ||
        before == 'thu' ||
        (word == 'ba' && context(i + 1) == 'chi') ||
        (context(i) == 'tam' && before == 'gao') ||
        cooked) {
      i++;
      continue;
    }
    var end = i + 1;
    // Parse a whole run or leave it intact. In particular, "hai ba" is
    // neither 23 nor a reason to silently discard one of the quantities.
    final meal = before == 'bua' || (before == 'so' && context(i - 2) == 'bua');
    while (!meal &&
        _numericAt(words, end) &&
        tokens[end].start > tokens[end - 1].end) {
      end++;
    }
    final after = context(end);
    final span = words.sublist(i, end);
    final inSlot =
        _units.contains(after) ||
        (after == 'trung' &&
            (context(end + 1) == 'luoc' ||
                (context(end + 1) == 'ga' && context(end + 2) == 'luoc'))) ||
        const {
          'bua',
          'so',
          'x',
          '×',
          'hiep',
          'lan',
          'rep',
          'reps',
        }.contains(before);
    if (!const {'gio', 'phut', 'giay'}.contains(after) &&
        (inSlot || span.length > 1 || word == 'mười') &&
        !(span.length == 1 && (word == 'không' || word == 'khong'))) {
      final number = _spoken(span);
      if (number != null) {
        output.write(input.substring(start, tokens[i].start));
        output.write(number);
        start = tokens[end - 1].end;
      }
    }
    i = end;
  }
  output.write(input.substring(start));
  return foldVietnamese(output.toString()).replaceAllMapped(
    RegExp(r'\b(\d+(?:[.,]\d+)?)\s*mi ?li ?lit\b'),
    (m) => '${m[1]} ml',
  );
}

final _lineBreak = RegExp(r'[\r\n\u2028\u2029]');
final _token = RegExp(r'[a-zà-ỹ\u0300-\u036f]+|[0-9]+|[^\s]');
final _digits = RegExp(r'^[0-9]+$');
const _units = {
  'gam',
  'gram',
  'grams',
  'g',
  'kg',
  'ki',
  'ky',
  'kilo',
  'kilogam',
  'lang',
  'can',
  'ml',
  'mililit',
  'mi',
  'lit',
  'kilogram',
  'cm',
  'hiep',
  'set',
  'sets',
  'lan',
  'rep',
  'reps',
  'bua',
  'ben',
  'x',
  '×',
  'to',
  'phan',
  'lat',
  'coc',
  'chai',
  'suat',
  'o',
  'vien',
  'goi',
  'cu',
  'thanh',
  'lon',
  'qua',
  'trai',
  'cai',
  'mieng',
  'bat',
  'chen',
  'dia',
  'hop',
  'ly',
  'muong',
  'thia',
};
// Recognize accented spellings before folding. For example, muối, từ and
// làm are ordinary words, not mươi, tư or lăm.
const _ones = {
  'không': 0,
  'khong': 0,
  'một': 1,
  'mot': 1,
  'hai': 2,
  'ba': 3,
  'bốn': 4,
  'bon': 4,
  'năm': 5,
  'nam': 5,
  'sáu': 6,
  'sau': 6,
  'bảy': 7,
  'bay': 7,
  'bẩy': 7,
  'tám': 8,
  'tam': 8,
  'chín': 9,
  'chin': 9,
};
const _scale = {
  'trăm',
  'tram',
  'nghìn',
  'nghin',
  'ngàn',
  'ngan',
  'mươi',
  'muoi',
};
const _decimal = {'phẩy', 'phay', 'chấm', 'cham'};
const _half = {'rưỡi', 'ruoi'};
bool _numericAt(List<String> words, int i) =>
    i < words.length && _numeric(words[i]);
bool _numeric(String word) =>
    _ones.containsKey(word) ||
    _digits.hasMatch(word) ||
    _scale.contains(word) ||
    _decimal.contains(word) ||
    _half.contains(word) ||
    const {
      'lẻ',
      'le',
      'linh',
      'mười',
      'mốt',
      'tư',
      'tu',
      'lăm',
      'lam',
    }.contains(word);

String? _spoken(List<String> words) {
  if (words.length > 16) return null;
  final point = words.indexWhere(_decimal.contains);
  if (point != -1) {
    final whole = _integer(words.sublist(0, point));
    final tail = words.sublist(point + 1);
    if (whole == null || tail.isEmpty) return null;
    // Decimal places are digits, not another amount. Preserve leading zeros.
    final fraction = tail.every(_ones.containsKey)
        ? tail.map((w) => _ones[w]!).join()
        : _integer(tail);
    return fraction == null ? null : '$whole.$fraction';
  }
  if (_half.contains(words.last)) {
    final whole = _integer(words.sublist(0, words.length - 1));
    if (whole == null) return null;
    if (const {'trăm', 'tram'}.contains(words[words.length - 2])) {
      return (int.parse(whole) + 50).toString();
    }
    if (const {
      'nghìn',
      'nghin',
      'ngàn',
      'ngan',
    }.contains(words[words.length - 2])) {
      return (int.parse(whole) + 500).toString();
    }
    return '$whole.5';
  }
  return _integer(words);
}

String? _integer(List<String> words) {
  if (words.isEmpty) return null;
  if (words.length == 1 && _digits.hasMatch(words.first)) return words.first;
  int? digit(String w) => _ones[w] ?? (w.length == 1 ? int.tryParse(w) : null);
  var i = 0, value = 0;
  if (words.length > 1 &&
      const {'ngàn', 'ngan', 'nghìn', 'nghin'}.contains(words[1])) {
    final thousands = digit(words.first);
    if (thousands == null || thousands == 0) return null;
    value = thousands * 1000;
    i += 2;
    if (i == words.length) return value.toString();
  }
  if (i + 1 < words.length && const {'trăm', 'tram'}.contains(words[i + 1])) {
    final hundreds = digit(words[i]);
    if (hundreds == null || (hundreds == 0 && value == 0)) return null;
    value += hundreds * 100;
    i += 2;
    if (i == words.length) return value.toString();
    if (const {'lẻ', 'le', 'linh'}.contains(words[i])) {
      if (i + 2 != words.length) return null;
      final rest = digit(words.last);
      return rest == null || rest == 0 ? null : (value + rest).toString();
    }
  }
  final rest = words.sublist(i);
  if (rest.length == 1 && value == 0 && digit(rest.first) != null) {
    return digit(rest.first).toString();
  }
  int tens;
  if (const {'mười', 'muoi'}.contains(rest.first)) {
    tens = 1;
    i++;
  } else if (rest.length >= 2 && const {'mươi', 'muoi'}.contains(rest[1])) {
    tens = digit(rest.first) ?? 0;
    if (tens < 2) return null;
    i += 2;
  } else {
    return null;
  }
  value += tens * 10;
  if (i == words.length) return value.toString();
  if (i + 1 != words.length) return null;
  final unit = switch (words.last) {
    'mốt' when tens > 1 => 1,
    'tư' || 'tu' when tens > 1 => 4,
    'lăm' || 'lam' => 5,
    final word => digit(word),
  };
  return unit == null || unit == 0 ? null : (value + unit).toString();
}
