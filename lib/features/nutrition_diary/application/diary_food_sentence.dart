import '../../assistant/application/review_assistant.dart' show foldVietnamese;
import '../../assistant/application/vietnamese_draft.dart';
import '../../assistant/domain/assistant_action.dart';
import '../../food_logging/domain/food_diary.dart';
import '../domain/meal_names.dart';

/// A sentence describes one day and one meal. No catalog ID, calories or
/// portion conversion can be supplied by speech recognition or interpretation.
final class DiaryFoodSentence {
  const DiaryFoodSentence._(this.day, this.meal, this.items);

  final String day;
  // 0 represents a snack only in the editor. FoodInput uses null for snack.
  final int meal;
  final List<DiaryFoodItem> items;

  static DiaryFoodSentence parse(
    String raw, {
    required DateTime today,
    required String defaultDay,
    required int defaultMeal,
  }) {
    if (raw.trim().isEmpty || raw.length > 500 || raw.contains('[unk]')) {
      throw const FormatException('Hãy nhập lại một câu ngắn, rõ tên món.');
    }
    var original = raw.toLowerCase().trim().replaceAll(RegExp(r'\s+'), ' ');
    // Preserve the pronoun “tôi” and the ingredient “tỏi” before folding.
    // In unaccented text, “toi an” usually means “tôi ăn”, not dinner.
    var text =
        normalizeVietnameseDraft(
              raw
                  .toLowerCase()
                  .replaceAll(RegExp(r'\btôi\b'), 'mình')
                  .replaceAll('tỏi', 'zztoi')
                  .replaceFirst(
                    RegExp(
                      r'(?<!bua )(?<!bữa )\btoi (?=an |ăn |uong |uống |da |đã |vua |vừa |moi |mới )',
                    ),
                    'minh ',
                  ),
            )
            .replaceFirst(RegExp(r'[.!]$'), '')
            .replaceAllMapped(
              RegExp(r'\b(sang|trua|toi|chieu|xe) (nay|qua)\b'),
              (m) => '${m[1]} hom ${m[2]}',
            );
    // Collapse common compound separators before splitting the food list.
    text = text
        .replaceAll(
          RegExp(r'\b(?:kem theo|cung voi|kem voi|va ca|va them|roi den)\b'),
          'va',
        )
        .replaceAll(RegExp(r'(?<!\d),\s*(?:va|roi|voi)\b'), ' va ');
    if (_unsafe.hasMatch(text)) {
      throw const FormatException(
        'Chỉ ghi món đã ăn. Hãy kiểm tra lại câu vừa nhập.',
      );
    }
    final days = RegExp(
      r'\b(?:vao )?(hom nay|hom qua|(?:ngay )?(\d{1,2})/(\d{1,2})/(\d{4}))\b',
    );
    final dates = days.allMatches(text).toList();
    if (dates.length > 1) {
      throw const FormatException('Hãy nhập riêng các ngày khác nhau.');
    }
    var day = defaultDay;
    if (dates.isNotEmpty) {
      final match = dates.single;
      day = switch (match[1]) {
        'hom nay' => diaryDate(today),
        'hom qua' => diaryDate(
          DateTime.utc(today.year, today.month, today.day - 1),
        ),
        _ =>
          '${match[4]}-${match[3]!.padLeft(2, '0')}-${match[2]!.padLeft(2, '0')}',
      };
      text = text.replaceFirst(days, ' ');
    }
    try {
      validateDiaryDate(day, today);
    } on FormatException {
      throw const FormatException(
        'Chọn hôm nay hoặc một ngày hợp lệ trong 365 ngày trước.',
      );
    }

    final matches = _meals.allMatches(text).toList();
    if (matches.length > 1) {
      throw const FormatException(
        'Bạn muốn ghi bữa nào? Hãy nhập mỗi lần một bữa.',
      );
    }
    var meal = defaultMeal;
    if (matches.isNotEmpty) {
      final slot = matches.single[1] ?? matches.single[2]!;
      meal = switch (slot) {
        'sang' => 1,
        'trua' => 2,
        'toi' => 3,
        'phu' || 'vat' || 'xe' || 'xe chieu' => 0,
        'chieu' => throw const FormatException(
          'Bạn ăn bữa xế hay bữa tối? Hãy ghi rõ trong câu.',
        ),
        _ when RegExp(r'^[1-8]$').hasMatch(slot) => int.parse(slot),
        _ => throw const FormatException('Hãy kiểm tra lại bữa ăn.'),
      };
      text = text.replaceFirst(_meals, ' ');
    }
    text = text
        .replaceAll('zztoi', 'toi')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .replaceFirst(RegExp(r'^[:,]\s*'), '')
        .replaceFirst(
          RegExp(
            r'^(?:(?:minh|em|ban|da|vua|moi|co|xin|hay|giup|cho|them|ghi lai|ghi|nhap|an|uong|vao|nhat ky)\b[ :,]*)+',
          ),
          '',
        )
        .replaceFirst(
          RegExp(r'(?: (?:vao nhat ky|cho minh|giup minh|nhe|nha|voi a))+$'),
          '',
        )
        .replaceFirst(RegExp(r'[,]\s*$'), '');
    if (meal < 0 || meal > 8) {
      throw const FormatException('Hãy chọn lại bữa ăn.');
    }
    if (text.isEmpty) {
      throw FormatException('${mealName(meal)}, bạn đã ăn món gì?');
    }
    // Dictation can insert a pause before a standalone cooking method.
    // Never swallow a following ingredient, quantity or decimal comma.
    text = text.replaceAll(_preparationPause, ' ');
    // Keep accents on the display label without editing the input controller.
    final normalized = foldVietnamese(
      original,
    ).replaceFirst(RegExp(r'[.!]$'), '');
    if (normalized.length ==
        original.replaceFirst(RegExp(r'[.!]$'), '').length) {
      for (final pause
          in _preparationPause.allMatches(normalized).toList().reversed) {
        original = original.replaceRange(pause.start, pause.end, ' ');
      }
    }
    final parts = text.split(
      RegExp(
        r'\s*(?:[;+]|(?<!\d),|,(?!\d)|\b(?:va|voi|(?<!nguyen )kem|cong|roi|cung)\b)\s*',
      ),
    );
    if (parts.length > 12) {
      throw const FormatException(
        'Hãy chia danh sách thành nhóm nhỏ hơn, tối đa 12 món.',
      );
    }
    return DiaryFoodSentence._(
      day,
      visibleMealSlot(meal),
      List.unmodifiable([
        for (final part in parts) DiaryFoodItem._parse(part.trim(), original),
      ]),
    );
  }

  FoodInput resolve(
    int index, {
    required DateTime today,
    int? chosenMeal,
    String? grams,
    DiaryFoodItem? edited,
  }) {
    final item = edited ?? items[index];
    final slot = visibleMealSlot(chosenMeal ?? meal);
    return FoodInput(
      query: item.query,
      quantity: grams?.trim().replaceAll(',', '.') ?? item.grams?.decimal ?? '',
      day: day,
      today: today,
      meal: slot == 0 ? null : slot,
    );
  }
}

final _meals = RegExp(
  r'\b(?:vao |cho )?(?:bua (?:so )?(\d+|phu|sang|trua|chieu|toi|xe(?: chieu)?)|(sang|trua|xe(?: chieu)?|chieu|toi|vat))\b',
);

final _unsafe = RegExp(
  r'\b(ngay mai|mai (?:an|uong|minh|se|toi|sang|trua)|hom kia|hom truoc|tuan|thang|nam ngoai|'
  r'xoa|huy|bo qua|dung (?:ghi|them|luu|an|uong)|(?:chua|khong) (?:he |muon |duoc )?(?:an|uong)|'
  r'khong (?:ghi|them|phai|luu)|hoac|hay la|thay vi|tru di|du dinh|'
  r'(?:dinh|se|nen|sap|muon|chuan bi) (?:an|uong)|bao nhieu|ke hoach|neu|'
  r'tap|hiep|reps?|can nang|vong eo|duoc khong|phai khong)\b|\?|'
  r'^(?:mai |lieu )|\bkhong$',
);

final _preparationPause = RegExp(
  r'(?<=[a-z])\s*,\s*(?=(?:nuong|luoc|hap|chien|nau|rang) chin\s*(?:$|[,;+]|\b(?:va|voi|kem|cong|roi|cung)\b))',
);

final class DiaryFoodItem {
  const DiaryFoodItem._(this.query, this.label, this.grams, this.portion);

  final String query;
  final String label;
  final FoodAmount? grams;

  /// What was said, not an estimate. Never used to construct a FoodAmount.
  final String? portion;

  // Restrict homophone repair to a single spoken item. Keep the precise
  // preparation, portion and mass. A suggestion never selects a catalog ID.
  DiaryFoodItem? get speechSuggestion {
    final suggested = switch (label) {
      'yến mạch cán dẹp' || 'yen mach can dep' => 'yến mạch cán dẹt',
      'ức gà bò ra nướng chín' ||
      'ức gà bỏ ra nướng chín' ||
      'bức ức gà bò ra nướng chín' ||
      'bức ức gà bỏ da nướng chín' ||
      'uc ga bo ra nuong chin' ||
      'buc uc ga bo ra nuong chin' ||
      'buc uc ga bo da nuong chin' => 'ức gà bỏ da nướng chín',
      'khoai lang luộc bò vỏ' => 'khoai lang luộc bỏ vỏ',
      'cá hổi đại tây dương nuôi sống' => 'cá hồi đại tây dương nuôi sống',
      _ => null,
    };
    if (suggested == null) return null;
    return DiaryFoodItem._(
      foldVietnamese(suggested),
      suggested,
      grams,
      portion,
    );
  }

  /// Editing a single description must not change other dishes, date or meal.
  static DiaryFoodItem description(String raw) {
    final original = raw.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    final part = normalizeVietnameseDraft(original.replaceAll('tỏi', 'zztoi'));
    if (original.isEmpty || _unsafe.hasMatch(part) || _meals.hasMatch(part)) {
      throw const FormatException('Chỉ nhập một món và khẩu phần.');
    }
    final item = _parse(part.replaceAll('zztoi', 'toi'), original);
    if (item.grams != null) {
      throw const FormatException('Nhập số gam ở ô khối lượng.');
    }
    return item;
  }

  // Move the decimal point in the original digits. No rounding or doubles.
  static FoodAmount _metricAmount(RegExpMatch match) {
    final unit = match[2]!;
    final shift = switch (unit) {
      'g' || 'gam' || 'gram' || 'grams' => 0,
      'lang' => 2,
      _ => 3,
    };
    final number = match[1] == 'nua' ? '0.5' : match[1]!.replaceAll(',', '.');
    final parts = number.split('.');
    if (parts.first.length > 1 && parts.first.startsWith('0')) {
      throw const FormatException();
    }
    var fraction = parts.length == 1 ? '' : parts.last;
    if (match[3] != null) {
      if (fraction.isNotEmpty) throw const FormatException();
      fraction = '5';
    }
    if (fraction.length > shift + 4) throw const FormatException();
    final scaled = parts.first + fraction.padRight(shift + 4, '0');
    final point = scaled.length - 4;
    final whole = scaled
        .substring(0, point)
        .replaceFirst(RegExp(r'^0+(?=\d)'), '');
    return FoodAmount.grams('$whole.${scaled.substring(point)}');
  }

  static DiaryFoodItem _parse(String part, String original) {
    part = part.replaceFirst(RegExp(r'^(?:an |uong |them )+'), '');
    final gramPattern = RegExp(
      r'\b(nua|\d+(?:[.,]\d+)?)\s*(g|grams?|gam|lang|kg|k[yi] ?lo(?: ?gam| ?gram)?|ki|ky|can)\b( ruoi\b)?',
    );
    final quantities = gramPattern.allMatches(part).toList();
    FoodAmount? grams;
    if (quantities.isNotEmpty) {
      final amount = quantities.first;
      if (quantities.length > 1 ||
          (amount.start != 0 && amount.end != part.length)) {
        throw const FormatException(
          'Tách từng món bằng dấu phẩy hoặc từ “và”.',
        );
      }
      try {
        grams = _metricAmount(amount);
      } on FormatException {
        throw const FormatException(
          'Nhập trên 0 đến 5.000 g, tối đa 4 chữ số lẻ.',
        );
      }
      part = part.replaceFirst(gramPattern, '').trim();
    }
    // Counts, volumes and household portions remain visible even if the
    // sentence also contains an explicit weight. Never infer a density.
    String? portion;
    final match = _prefix.firstMatch(part) ?? _suffix.firstMatch(part);
    if (match != null) {
      final count = match[1]!.replaceAll('.', ',');
      final unit = _units[match[2]];
      if (unit == null && grams != null) {
        throw const FormatException('Mỗi món chỉ cần một khối lượng.');
      }
      if (count != 'nua' && !RegExp(r'[1-9]').hasMatch(count)) {
        throw const FormatException('Hãy kiểm tra số lượng đã ăn.');
      }
      portion = [count == 'nua' ? 'nửa' : count, ?unit].join(' ');
      part = part.replaceRange(match.start, match.end, '').trim();
    }
    if (portion != null && _units.containsKey(part)) {
      throw const FormatException('Bạn ăn món gì? Thêm tên món sau số lượng.');
    }
    if (!RegExp(r'^[a-z ]+$').hasMatch(part) ||
        part.length > 120 ||
        RegExp(
          r'\b(?:bua|gram|gam|g|ngay|hom|ml|kg|va|voi|khong ghi)\b',
        ).hasMatch(part)) {
      throw const FormatException('Kiểm tra tên món, số gam, ngày và bữa.');
    }
    final folded = foldVietnamese(original);
    final at =
        RegExp(r'\b' + RegExp.escape(part) + r'\b').firstMatch(folded)?.start ??
        -1;
    final label = at >= 0 && folded.length == original.length
        ? original.substring(at, at + part.length)
        : part;
    return DiaryFoodItem._(part, label, grams, portion);
  }

  static const _units = {
    'qua': 'quả',
    'trai': 'trái',
    'bat': 'bát',
    'chen': 'chén',
    'to': 'tô',
    'dia': 'đĩa',
    'phan': 'phần',
    'mieng': 'miếng',
    'lat': 'lát',
    'cai': 'cái',
    'hop': 'hộp',
    'hu': 'hũ',
    'ly': 'ly',
    'coc': 'cốc',
    'chai': 'chai',
    'ml': 'ml',
    'muong': 'muỗng',
    'thia': 'thìa',
    'suat': 'suất',
    'o': 'ổ',
    'vien': 'viên',
    'goi': 'gói',
    'cu': 'củ',
    'thanh': 'thanh',
    'lon': 'lon',
    'lit': 'lít',
  };
  static const _count = r'(nua|\d+(?:[.,]\d+)?)';
  static final _unit = "(${_units.keys.join('|')})";
  static final _prefix = RegExp('^$_count *$_unit? ');
  static final _suffix = RegExp(' $_count *$_unit\$');
}

const _roastedChickenBreast = 'Ức gà bỏ da, không xương, nướng chín';

/// Only expands typed search terms, never a catalog ID or preparation.
String? diaryFoodAlias(String query) => switch (foldVietnamese(query)) {
  'uc ga bo da nuong chin' => _roastedChickenBreast,
  'trung luoc' ||
  'trung ga luoc' ||
  'trung luoc chin' => 'Trứng gà nguyên quả, luộc chín',
  'trung chien' || 'trung ran' => 'Trứng gà nguyên quả, chiên',
  'dau phong' || 'lac rang' => 'Đậu phộng rang',
  'kho qua' => 'Mướp đắng',
  'bong cai trang' => 'Súp lơ trắng',
  'thom' => 'Dứa tươi',
  'com trang' => 'Cơm gạo trắng',
  'com lut' => 'Cơm gạo lứt',
  'dau hu' || 'dau hu cung' => 'Đậu phụ cứng',
  'dau tuong' => 'Đậu nành',
  'thit lon' || 'thit heo' => 'Thăn nội heo',
  'bi zucchini' => 'Bí ngòi',
  'sup lo xanh' => 'Bông cải xanh',
  'rau bina' => 'Cải bó xôi',
  'dua chuot' => 'Dưa leo',
  'bo lac' => 'Bơ đậu phộng',
  'bap ngot' => 'Ngô ngọt',
  'mi ong' => 'Mì pasta',
  'ca hoi' => 'Cá hồi Đại Tây Dương',
  _ => null,
};

String diaryFoodLookup(String query) =>
    diaryFoodAlias(query) ??
    switch (foldVietnamese(query)) {
      // V18: suggest a candidate only in the draft picker. Keep the transcript.
      'uc ga bo ra nuong chin' ||
      'buc uc ga bo ra nuong chin' ||
      'buc uc ga bo da nuong chin' => _roastedChickenBreast,
      // Only a proposed search term. Raw and cooked labels remain distinct.
      'ca hoi dai tay duong nuoi song' => 'Cá hồi Đại Tây Dương nuôi, sống',
      // Search by the grain name. The user must still choose the product.
      'com gao trang nau chin' || 'com trang nau chin' => 'Cơm gạo trắng',
      // Expand only the exact ASR error in the draft picker, never in typed search.
      'yen mach can dep' => 'Yến mạch cán dẹt',
      'uc ga' => 'Ức gà',
      _ => query,
    };
