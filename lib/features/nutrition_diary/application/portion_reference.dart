import '../domain/nutrition_food.dart';
import '../../../core/vi_format.dart';
import '../../food_logging/domain/food_diary.dart';
import '../../assistant/application/review_assistant.dart' show foldVietnamese;
import 'diary_food_sentence.dart';

/// Local, user-selected estimates only. No catalog portion ID is issued.
/// See docs/m6/M6_FOOD_POLICY_V2.md for the reference measures and limitations.
enum PortionReference {
  egg('Trứng gà luộc', 'quả lớn', 500, 'USDA · Trứng gà luộc bỏ vỏ', 'Trứng'),
  rice(
    'Cơm trắng chín',
    'bát con ngang miệng',
    1500,
    'Viện Dinh dưỡng · Cơm tẻ đã nấu',
    'Cơm gạo trắng',
  ),
  riceLight(
    'Cơm trắng chín',
    'lưng bát con',
    1000,
    'Viện Dinh dưỡng · Cơm tẻ đã nấu',
    'Cơm gạo trắng',
  ),
  banana(
    'Chuối tươi',
    'quả vừa',
    1180,
    'USDA · Chuối cỡ vừa đã bóc vỏ',
    'Chuối',
  ),
  eggSmall(
    'Trứng gà luộc',
    'quả nhỏ',
    380,
    'USDA · Ước theo cỡ trứng nhỏ, phần ăn bỏ vỏ',
    'Trứng',
  ),
  eggMedium(
    'Trứng gà luộc',
    'quả vừa',
    440,
    'USDA · Ước theo cỡ trứng vừa, phần ăn bỏ vỏ',
    'Trứng',
  ),
  bananaSmall(
    'Chuối tươi',
    'quả nhỏ',
    1010,
    'USDA · Chuối nhỏ đã bóc vỏ',
    'Chuối',
  ),
  bananaLarge(
    'Chuối tươi',
    'quả lớn',
    1360,
    'USDA · Chuối lớn đã bóc vỏ',
    'Chuối',
  ),
  milkCup(
    'Sữa bò nguyên kem',
    'cốc 240 ml',
    2490,
    'USDA · Sữa bò nguyên kem, cốc đong 240 ml theo FDA',
    'Sữa bò nguyên kem',
  ),
  milkPack(
    'Sữa bò nguyên kem',
    'hộp 200 ml',
    2075,
    'USDA · Quy đổi từ 249 g mỗi cốc 240 ml theo FDA. Kiểm tra dung tích trên hộp',
    'Sữa bò nguyên kem',
  ),
  yogurt(
    'Sữa chua Hy Lạp không béo',
    'hũ mẫu',
    1560,
    'USDA · Hũ mẫu, hãy kiểm tra số gam trên nhãn',
    'Sữa chua Hy Lạp',
  ),
  bread(
    'Bánh mì nguyên cám',
    'lát',
    320,
    'USDA · Một lát bánh mì nguyên cám cắt sẵn',
    'Bánh mì nguyên cám',
  ),
  sweetPotato(
    'Khoai lang nướng',
    'củ vừa',
    1140,
    'USDA · Chỉ phần thịt khoai đã nướng',
    'Khoai lang nướng',
  ),
  apple(
    'Táo tươi',
    'quả vừa',
    1820,
    'USDA · Táo tươi cả vỏ, bỏ lõi',
    'Táo tươi',
  ),
  orange('Cam tươi', 'quả vừa', 1310, 'USDA · Cam tươi bỏ vỏ', 'Cam tươi'),
  mango(
    'Xoài tươi',
    'quả mẫu',
    3360,
    'USDA · Chỉ thịt xoài, không tính hạt và vỏ',
    'Xoài tươi',
  ),
  tomato('Cà chua', 'quả vừa', 1230, 'USDA · Cà chua đỏ chín, tươi', 'Cà chua'),
  peanut(
    'Bơ đậu phộng mịn',
    'thìa canh',
    160,
    'USDA · Bơ đậu phộng mịn không muối, thìa đong chuẩn',
    'Bơ đậu phộng',
  ),
  appleSmall(
    'Táo tươi',
    'quả nhỏ',
    1490,
    'USDA · Táo tươi, phần ăn được cỡ nhỏ',
    'Táo tươi',
  ),
  appleLarge(
    'Táo tươi',
    'quả lớn',
    2230,
    'USDA · Táo tươi, phần ăn được cỡ lớn',
    'Táo tươi',
  ),
  orangeSmall(
    'Cam tươi',
    'quả nhỏ',
    960,
    'USDA · Cam tươi, phần ăn được cỡ nhỏ',
    'Cam tươi',
  ),
  orangeLarge(
    'Cam tươi',
    'quả lớn',
    1840,
    'USDA · Cam tươi, phần ăn được cỡ lớn',
    'Cam tươi',
  ),
  tomatoSmall(
    'Cà chua',
    'quả nhỏ',
    910,
    'USDA · Cà chua, phần ăn được cỡ nhỏ',
    'Cà chua',
  ),
  tomatoLarge(
    'Cà chua',
    'quả lớn',
    1820,
    'USDA · Cà chua, phần ăn được cỡ lớn',
    'Cà chua',
  ),
  sweetPotatoSmall(
    'Khoai lang nướng',
    'củ nhỏ',
    600,
    'USDA · Khoai lang nướng, phần ăn được cỡ nhỏ',
    'Khoai lang nướng',
  ),
  sweetPotatoLarge(
    'Khoai lang nướng',
    'củ lớn',
    1800,
    'USDA · Khoai lang nướng, phần ăn được cỡ lớn',
    'Khoai lang nướng',
  ),
  oilSmall(
    'Dầu ô liu',
    'thìa cà phê',
    45,
    'USDA và NIST · Thìa đong chuẩn',
    'Dầu ô liu',
  ),
  oilLarge(
    'Dầu ô liu',
    'thìa canh',
    135,
    'USDA · Thìa đong chuẩn',
    'Dầu ô liu',
  );

  const PortionReference(
    this.title,
    this.unit,
    this.tenths,
    this.basis,
    this.lookup,
  );
  final String title, unit, basis, lookup;
  final int tenths;
  String get perUnit => _fixed(tenths * 1000);
  String get catalogName => _identity.$4;

  // A counted egg without a cooking method still needs a choice.
  static PortionReference? forDraft(String query, PortionEstimate? portion) {
    final ref = portion?.ref;
    if (ref == egg || ref == eggSmall || ref == eggMedium) {
      return query.split(' ').contains('luoc') ? ref : null;
    }
    return ref ??
        switch (query) {
          'trung luoc' ||
          'trung ga luoc' ||
          'trung luoc chin' ||
          'trung ga luoc chin' => egg,
          'com trang chin' || 'com gao trang chin' => rice,
          'chuoi chin' => banana,
          _ => null,
        };
  }

  bool matches(NutritionFood food) {
    final s = food.source;
    if (food.kind != 'catalog' ||
        s == null ||
        s.type != 'usda_fdc' ||
        food.portionId != null) {
      return false;
    }
    final (ref, version, preparation, name) = _identity;
    return s.reference == ref &&
        s.version == version &&
        s.preparation == preparation &&
        food.name == name;
  }

  (String, String, String, String) get _identity => switch (this) {
    egg || eggSmall || eggMedium => (
      'fdc:173424',
      'SR Legacy, April 2018',
      'cooked, hard-boiled',
      'Trứng gà nguyên quả, luộc chín',
    ),
    rice || riceLight => (
      'fdc:169757',
      'SR Legacy, April 2018',
      'cooked, unenriched, without salt',
      'Cơm gạo trắng hạt dài, không tăng cường vi chất, nấu chín, không muối',
    ),
    banana || bananaSmall || bananaLarge => (
      'fdc:1105314',
      'Foundation Foods, April 2026',
      'raw, peeled, ripe or slightly ripe',
      'Chuối chín hoặc hơi chín, tươi',
    ),
    milkCup || milkPack => (
      'fdc:746782',
      'Foundation Foods, April 2026',
      'as sold, 3.25% milkfat, added vitamin D',
      'Sữa bò nguyên kem 3,25% chất béo',
    ),
    yogurt => (
      'fdc:330137',
      'Foundation Foods, April 2026',
      'as sold, plain, nonfat',
      'Sữa chua Hy Lạp không béo, nguyên vị, không thêm đường',
    ),
    bread => (
      'fdc:172688',
      'SR Legacy, April 2018',
      'ready to eat, commercially prepared',
      'Bánh mì nguyên cám sản xuất thương mại',
    ),
    sweetPotato || sweetPotatoSmall || sweetPotatoLarge => (
      'fdc:168483',
      'SR Legacy, April 2018',
      'baked in skin, flesh only, without salt',
      'Khoai lang nướng trong vỏ, chỉ phần thịt, không muối',
    ),
    apple || appleSmall || appleLarge => (
      'fdc:171688',
      'SR Legacy, April 2018',
      'raw, with skin',
      'Táo tươi còn vỏ',
    ),
    orange ||
    orangeSmall ||
    orangeLarge => ('fdc:169097', 'SR Legacy, April 2018', 'raw', 'Cam tươi'),
    mango => (
      'fdc:169910',
      'SR Legacy, April 2018',
      'raw, edible portion',
      'Xoài tươi',
    ),
    tomato || tomatoSmall || tomatoLarge => (
      'fdc:170457',
      'SR Legacy, April 2018',
      'raw, red, ripe',
      'Cà chua đỏ chín, tươi',
    ),
    peanut => (
      'fdc:172470',
      'SR Legacy, April 2018',
      'ready to eat, smooth, without salt',
      'Bơ đậu phộng mịn, không muối',
    ),
    oilSmall || oilLarge => (
      'fdc:171413',
      'SR Legacy, April 2018',
      'as sold',
      'Dầu ô liu dùng cho salad hoặc nấu ăn',
    ),
  };

  // USDA batch_01.json, kcal/protein/carbohydrate/fat per edible 100 g.
  // Preview only for accepted references. The live result still requires selection.
  FoodNutrition get previewPer100g {
    const rows = {
      'fdc:173424': ['155', '12.6', '1.12', '10.6'],
      'fdc:169757': ['130', '2.69', '28.2', '0.28'],
      'fdc:1105314': ['97.0', '0.74', '23.0', '0.29'],
      'fdc:746782': ['60.0', '3.27', '4.63', '3.2'],
      'fdc:330137': ['61.0', '10.3', '3.64', '0.37'],
      'fdc:172688': ['252', '12.4', '42.7', '3.5'],
      'fdc:168483': ['90.0', '2.01', '20.7', '0.15'],
      'fdc:171688': ['52.0', '0.26', '13.8', '0.17'],
      'fdc:169097': ['47.0', '0.94', '11.8', '0.12'],
      'fdc:169910': ['60.0', '0.82', '15.0', '0.38'],
      'fdc:170457': ['18.0', '0.88', '3.89', '0.2'],
      'fdc:172470': ['598', '22.2', '22.3', '51.4'],
      'fdc:171413': ['884', '0.0', '0.0', '100'],
    };
    final v = rows[_identity.$1]!;
    return FoodNutrition({
      'kcal': v[0],
      'protein': v[1],
      'carb': v[2],
      'fat': v[3],
    });
  }
}

String _fixed(int tenThousandths) {
  final fraction = (tenThousandths % 10000)
      .toString()
      .padLeft(4, '0')
      .replaceFirst(RegExp(r'0+$'), '');
  return '${tenThousandths ~/ 10000}${fraction.isEmpty ? '' : '.$fraction'}';
}

final class PortionEstimate {
  const PortionEstimate._(this.ref, this.hundredths);
  final PortionReference ref;
  final int hundredths;
  String get grams => _fixed(ref.tenths * hundredths * 10);
  String get count => _fixed(hundredths * 100);
  String get summary => '${viNumber(count)} ${ref.unit} ≈ ${viNumber(grams)} g';
  static PortionEstimate? from(PortionReference ref, int count) {
    if (count <= 0 || count > 500000 || count * ref.tenths > 5000000) {
      return null;
    }
    final value = PortionEstimate._(ref, count);
    FoodAmount.grams(value.grams);
    return value;
  }

  static PortionEstimate? suggest(DiaryFoodItem? item) {
    if (item == null || item.grams != null || item.portion == null) return null;
    var part = foldVietnamese(item.portion!);
    if (RegExp(
          r'^trung(?: ga)? luoc(?: chin)?(?: lon| to| vua| nho)?$',
        ).hasMatch(item.query) &&
        RegExp(r'^(nua|[0-9]+(?:[.,][0-9]+)?)$').hasMatch(part)) {
      part = '$part qua';
    }
    final match = RegExp(
      r'^(nua|(?:0|[1-9]\d{0,3})(?:[.,]\d{1,2})?) (qua|trai|chen|bat|thia|muong|cai|coc|ly|ml|lat|cu|hu)$',
    ).firstMatch(part);
    if (match == null) return null;
    final parts = match[1] == 'nua'
        ? ['0', '5']
        : match[1]!.split(RegExp('[.,]'));
    final count =
        int.parse(parts.first) * 100 +
        (parts.length == 1 ? 0 : int.parse(parts.last.padRight(2, '0')));
    final unit = match[2];
    final q = item.query;
    final wholeMilk = RegExp(r'^sua (?:bo )?nguyen kem$').hasMatch(q);
    if (unit == 'ml' && wholeMilk && count % 200 == 0) {
      return from(PortionReference.milkPack, count ~/ 200);
    }
    final ref = switch (unit) {
      'qua' || 'trai'
          when RegExp(r'^tao(?: tuoi)? (?:nho|lon|to|vua)$').hasMatch(q) =>
        q.endsWith(' nho')
            ? PortionReference.appleSmall
            : q.endsWith(' vua')
            ? PortionReference.apple
            : PortionReference.appleLarge,
      'qua' || 'trai'
          when RegExp(r'^cam(?: tuoi)? (?:nho|lon|to|vua)$').hasMatch(q) =>
        q.endsWith(' nho')
            ? PortionReference.orangeSmall
            : q.endsWith(' vua')
            ? PortionReference.orange
            : PortionReference.orangeLarge,
      'qua' || 'trai'
          when RegExp(r'^ca chua (?:nho|lon|to|vua)$').hasMatch(q) =>
        q.endsWith(' nho')
            ? PortionReference.tomatoSmall
            : q.endsWith(' vua')
            ? PortionReference.tomato
            : PortionReference.tomatoLarge,
      'cu' when RegExp(r'^khoai lang nuong (?:nho|lon|to|vua)$').hasMatch(q) =>
        q.endsWith(' nho')
            ? PortionReference.sweetPotatoSmall
            : q.endsWith(' vua')
            ? PortionReference.sweetPotato
            : PortionReference.sweetPotatoLarge,
      'coc' || 'ly' when wholeMilk => PortionReference.milkCup,
      'lat' when q == 'banh mi nguyen cam' => PortionReference.bread,
      'cu' when q == 'khoai lang nuong' => PortionReference.sweetPotato,
      'hu' when q == 'sua chua hy lap khong beo' => PortionReference.yogurt,
      'qua' ||
      'trai' when q == 'tao' || q == 'tao tuoi' => PortionReference.apple,
      'qua' ||
      'trai' when q == 'cam' || q == 'cam tuoi' => PortionReference.orange,
      'qua' ||
      'trai' when q == 'xoai' || q == 'xoai tuoi' => PortionReference.mango,
      'qua' || 'trai' when q == 'ca chua' => PortionReference.tomato,
      'muong' || 'thia' when q == 'canh bo dau phong' || q == 'canh bo lac' =>
        PortionReference.peanut,

      'qua' || 'cai'
          when RegExp(
            r'^trung(?: ga)?(?: luoc(?: chin)?)?(?: lon| to| vua| nho)?$',
          ).hasMatch(q) =>
        q.endsWith(' nho')
            ? PortionReference.eggSmall
            : q.endsWith(' vua')
            ? PortionReference.eggMedium
            : PortionReference.egg,
      'qua' || 'trai'
          when RegExp(
            r'^chuoi(?: chin)?(?: vua| nho| lon| to)?$',
          ).hasMatch(q) =>
        q.endsWith(' nho')
            ? PortionReference.bananaSmall
            : q.endsWith(' lon') || q.endsWith(' to')
            ? PortionReference.bananaLarge
            : PortionReference.banana,
      'chen' || 'bat'
          when RegExp(r'^com(?:(?: gao)? trang)?(?: chin)?$').hasMatch(q) =>
        PortionReference.rice,
      'muong' || 'thia'
          when RegExp(r'^ca phe dau (o liu|oliu|olive)$').hasMatch(q) =>
        PortionReference.oilSmall,
      'muong' || 'thia'
          when RegExp(r'^canh dau (o liu|oliu|olive)$').hasMatch(q) =>
        PortionReference.oilLarge,
      _ => null,
    };
    return ref == null ? null : from(ref, count);
  }
}

/// Reference bowls, not a universal conversion or a food ID.
enum PhoSample {
  beef('Bò chín', 140, 55, 370, 8, 291, 161, 51, 453, 296),
  rare('Bò tái', 140, 42, 300, 8, 276, 134, 46, 453, 299),
  chicken('Gà', 150, 50, 370, 20, 343, 152, 95, 490, 304);

  const PhoSample(
    this.label,
    this.noodles,
    this.meat,
    this.broth,
    this.onion,
    this.kcal,
    this.protein10,
    this.fat10,
    this.carb10,
    this.page,
  );
  final String label;
  final int noodles, meat, broth, onion, kcal, protein10, fat10, carb10, page;
  static PhoServing? forDish(String text) {
    final s = foldVietnamese(text);
    final match = RegExp(
      r'^(?:(?:mot|1) (?:to|bat) )?(?:(nho|lon|to|vua) )?pho(?: (bo chin|bo tai|bo|ga))?(?: (nho|lon|to|vua))?$',
    ).firstMatch(s);
    if (match == null || match[1] != null && match[3] != null) return null;
    return (
      kind: switch (match[2]) {
        'ga' => chicken,
        'bo tai' => rare,
        _ => beef,
      },
      quarters: switch (match[1] ?? match[3]) {
        'nho' => 3,
        'lon' || 'to' => 5,
        _ => 4,
      },
    );
  }
}

typedef PhoServing = ({PhoSample kind, int quarters});
