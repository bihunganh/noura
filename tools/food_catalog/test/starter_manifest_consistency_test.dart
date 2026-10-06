import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:unorm_dart/unorm_dart.dart' as unicode;

import 'package:noura_food_catalog/food_catalog.dart';

Map<String, Object?> _object(Object? value) =>
    (value as Map).cast<String, Object?>();

List<Map<String, Object?>> _objects(Object? value) =>
    (value as List).map(_object).toList();

void main() {
  const manifestPath = '../../data/food_catalog/manifest.v1.json';
  const schemaPath = '../../data/food_catalog/manifest.v1.schema.json';
  const researchRoot = '../../data/food_catalog/research/starter_v1';
  const attribution =
      'U.S. Department of Agriculture, Agricultural Research Service, '
      'FoodData Central';
  const licenseNote =
      'USDA FoodData Central data is dedicated to the public domain under '
      'CC0 1.0. Attribution retained: U.S. Department of Agriculture, '
      'Agricultural Research Service, FoodData Central.';
  const reviewedAt = '2026-09-25T15:26:48Z';
  const manifestReviewedAt = '2026-10-06T10:30:51Z';

  const expectedFdcIds = [
    '2646170',
    '171477',
    '172388',
    '173424',
    '168250',
    '174693',
    '175168',
    '334194',
    '171971',
    '175177',
    '172475',
    '174271',
    '174257',
    '746782',
    '330137',
    '169757',
    '169704',
    '2346396',
    '172688',
    '168914',
    '168928',
    '170093',
    '168483',
    '169999',
    '168917',
    '1105314',
    '171688',
    '169097',
    '169910',
    '169926',
    '167765',
    '171705',
    '169967',
    '168463',
    '2258586',
    '2346406',
    '170457',
    '169976',
    '171413',
    '172470',
  ];
  const expectedNames = [
    'Ức gà bỏ da, không xương, sống',
    'Ức gà bỏ da, không xương, nướng chín',
    'Thịt đùi gà, chỉ phần thịt, bỏ da, nướng chín',
    'Trứng gà nguyên quả, luộc chín',
    'Thăn nội heo nạc, nướng chín',
    'Thăn bò trên nạc, nướng chín',
    'Cá hồi Đại Tây Dương nuôi, nấu chín bằng nhiệt khô',
    'Cá ngừ light đóng hộp ngâm nước, phần cái để ráo',
    'Tôm bóc vỏ nấu chín, nhiều loài',
    'Cá rô phi, nấu chín bằng nhiệt khô',
    'Đậu phụ cứng làm với canxi sulfat, chưa nấu',
    'Đậu nành hạt khô, luộc chín, không muối',
    'Đậu xanh nguyên hạt, luộc chín, không muối',
    'Sữa bò nguyên kem 3,25% chất béo',
    'Sữa chua Hy Lạp không béo, nguyên vị, không thêm đường',
    'Cơm gạo trắng hạt dài, không tăng cường vi chất, nấu chín, '
        'không muối',
    'Cơm gạo lứt hạt dài, nấu chín',
    'Yến mạch cán dẹt loại truyền thống, khô',
    'Bánh mì nguyên cám sản xuất thương mại',
    'Mì gạo, nấu chín',
    'Mì pasta không tăng cường vi chất, nấu chín, không thêm muối',
    'Khoai tây nướng nguyên vỏ, không muối',
    'Khoai lang nướng trong vỏ, chỉ phần thịt, không muối',
    'Ngô ngọt vàng, luộc, để ráo, không muối',
    'Hạt diêm mạch (quinoa), nấu chín',
    'Chuối chín hoặc hơi chín, tươi',
    'Táo tươi còn vỏ',
    'Cam tươi',
    'Xoài tươi',
    'Đu đủ tươi',
    'Dưa hấu tươi',
    'Quả bơ tươi',
    'Bông cải xanh, luộc, để ráo, không muối',
    'Cải bó xôi, luộc, để ráo, không muối',
    'Cà rốt tươi',
    'Dưa leo tươi còn vỏ',
    'Cà chua đỏ chín, tươi',
    'Bắp cải, luộc, để ráo, không muối',
    'Dầu ô liu dùng cho salad hoặc nấu ăn',
    'Bơ đậu phộng mịn, không muối',
  ];
  const expectedPreparations = [
    'raw, boneless, skinless',
    'cooked, roasted, boneless, skinless',
    'cooked, roasted, meat only, skinless',
    'cooked, hard-boiled',
    'cooked, roasted, separable lean only',
    'cooked, grilled, separable lean only',
    'cooked, dry heat',
    'canned in water, drained solids',
    'cooked, moist heat, shell removed',
    'cooked, dry heat',
    'raw, unheated',
    'cooked, boiled, without salt',
    'cooked, boiled, without salt',
    'as sold, 3.25% milkfat, added vitamin D',
    'as sold, plain, nonfat',
    'cooked, unenriched, without salt',
    'cooked, salt unspecified',
    'dry, uncooked, rolled',
    'ready to eat, commercially prepared',
    'cooked',
    'cooked, unenriched, without added salt',
    'baked, flesh and skin, without salt',
    'baked in skin, flesh only, without salt',
    'cooked, boiled, drained, without salt',
    'cooked, salt unspecified',
    'raw, peeled, ripe or slightly ripe',
    'raw, with skin',
    'raw',
    'raw, edible portion',
    'raw, ripeness unspecified',
    'raw, seed and rind state unspecified',
    'raw',
    'cooked, boiled, drained, without salt',
    'cooked, boiled, drained, without salt',
    'raw, mature',
    'raw, with peel',
    'raw, red, ripe',
    'cooked, boiled, drained, without salt',
    'as sold',
    'ready to eat, smooth, without salt',
  ];
  const expectedGroups = [
    'fitness_basic',
    'fitness_basic',
    'fitness_basic',
    'fitness_basic',
    'fitness_basic',
    'fitness_basic',
    'fitness_basic',
    'fitness_basic',
    'fitness_basic',
    'fitness_basic',
    'fitness_basic',
    'fitness_basic',
    'fitness_basic',
    'fitness_basic',
    'fitness_basic',
    'fitness_basic',
    'fitness_basic',
    'fitness_basic',
    'western',
    'vietnamese',
    'western',
    'fitness_basic',
    'fitness_basic',
    'vietnamese',
    'fitness_basic',
    'vietnamese',
    'western',
    'vietnamese',
    'vietnamese',
    'vietnamese',
    'vietnamese',
    'western',
    'western',
    'vietnamese',
    'western',
    'vietnamese',
    'western',
    'vietnamese',
    'fitness_basic',
    'fitness_basic',
  ];
  const expectedNormalizedNames = [
    'uc ga bo da, khong xuong, song',
    'uc ga bo da, khong xuong, nuong chin',
    'thit dui ga, chi phan thit, bo da, nuong chin',
    'trung ga nguyen qua, luoc chin',
    'than noi heo nac, nuong chin',
    'than bo tren nac, nuong chin',
    'ca hoi dai tay duong nuoi, nau chin bang nhiet kho',
    'ca ngu light dong hop ngam nuoc, phan cai de rao',
    'tom boc vo nau chin, nhieu loai',
    'ca ro phi, nau chin bang nhiet kho',
    'dau phu cung lam voi canxi sulfat, chua nau',
    'dau nanh hat kho, luoc chin, khong muoi',
    'dau xanh nguyen hat, luoc chin, khong muoi',
    'sua bo nguyen kem 3,25% chat beo',
    'sua chua hy lap khong beo, nguyen vi, khong them duong',
    'com gao trang hat dai, khong tang cuong vi chat, nau chin, khong muoi',
    'com gao lut hat dai, nau chin',
    'yen mach can det loai truyen thong, kho',
    'banh mi nguyen cam san xuat thuong mai',
    'mi gao, nau chin',
    'mi pasta khong tang cuong vi chat, nau chin, khong them muoi',
    'khoai tay nuong nguyen vo, khong muoi',
    'khoai lang nuong trong vo, chi phan thit, khong muoi',
    'ngo ngot vang, luoc, de rao, khong muoi',
    'hat diem mach (quinoa), nau chin',
    'chuoi chin hoac hoi chin, tuoi',
    'tao tuoi con vo',
    'cam tuoi',
    'xoai tuoi',
    'du du tuoi',
    'dua hau tuoi',
    'qua bo tuoi',
    'bong cai xanh, luoc, de rao, khong muoi',
    'cai bo xoi, luoc, de rao, khong muoi',
    'ca rot tuoi',
    'dua leo tuoi con vo',
    'ca chua do chin, tuoi',
    'bap cai, luoc, de rao, khong muoi',
    'dau o liu dung cho salad hoac nau an',
    'bo dau phong min, khong muoi',
  ];
  const qualifierSummaries = [
    'Boneless skinless breast meat; raw.',
    'Breast meat only; bone and skin removed; roasted. Archive portions not '
        'inherited.',
    'Thigh meat only; skin excluded. Skin-on archive portion rejected.',
    'Whole hard-boiled egg; shell excluded. One-egg archive portion not '
        'inherited.',
    'Tenderloin, separable lean only; roasted.',
    'Boneless top-sirloin filet; separable lean only; 0-inch external-fat '
        'trim; all grades; grilled.',
    'Farmed Atlantic salmon; dry heat.',
    'Light tuna canned in water; drained solids; no without-salt claim.',
    'Mixed-species shrimp; moist-heat cooked; shell removed; may contain '
        'moisture-retention additives.',
    'Tilapia edible flesh; dry heat; no breading.',
    'Firm tofu; calcium-sulfate coagulant; unheated; packing-liquid state not '
        'claimed.',
    'Mature soybean seeds; boiled without salt; cooking liquid excluded.',
    'Mature whole mung beans; boiled without salt; not sprouts, split beans, '
        'noodles, or starch.',
    'Whole milk with 3.25% milkfat and added vitamin D; pasteurization and '
        'homogenization unspecified.',
    'Plain nonfat Greek yogurt; no quantified sugar or ingredient-list claim.',
    'Regular long-grain white rice; unenriched; cooked without salt. Archive '
        'portions not inherited.',
    'Long-grain brown rice; cooking method and salt unspecified; USDA Food '
        'Distribution Program scope. Archive portions not inherited.',
    'Whole-grain rolled old-fashioned oats; dry and uncooked. RACC portion '
        'not inherited.',
    'Commercially prepared whole-wheat bread; fortification unspecified. '
        'Slice portions not inherited.',
    'Generic cooked rice noodles; no Vietnamese bun-form claim. Archive '
        'portions not inherited.',
    'Generic-shape unenriched pasta; cooked without added salt. Archive '
        'portions not inherited.',
    'Baked potato flesh and skin; without salt. Whole-potato portions not '
        'inherited.',
    'Baked in skin; measured flesh only; without salt; cultivar and flesh '
        'color unspecified. Portions not inherited.',
    'Yellow sweet corn; boiled, drained, without salt; cob excluded. Archive '
        'portions not inherited.',
    'Cooked quinoa; cooking method, liquid, and salt status unspecified. '
        'Archive portions not inherited.',
    'Ripe or slightly ripe raw banana; peeled; cultivar unspecified. Archive '
        'portions not inherited.',
    'Raw apple with skin; USDA Food Distribution Program scope; core, stem, '
        'and seed disposition not inferred. Portions not inherited.',
    'Raw orange, all commercial varieties; cultivar, peel, and seed detail '
        'not narrowed. Portions not inherited.',
    'Raw edible mango without refuse; cultivar and ripeness unspecified. '
        'Portions not inherited.',
    'Raw papaya; ripeness, cultivar, skin, and seed state unspecified. '
        'Portions not inherited.',
    'Raw watermelon; seed, cultivar, flesh, and rind state unspecified. '
        'Portions not inherited.',
    'Raw avocado, all commercial varieties; cultivar, geography, skin, and '
        'stone detail not narrowed. Portions not inherited.',
    'Broccoli; boiled, drained, without salt; component ratio unspecified. '
        'Portions not inherited.',
    'Spinach; boiled, drained, without salt. Rau bina remains unavailable as '
        'an alias; portions not inherited.',
    'Mature raw carrot; not baby carrot; peel state unspecified. Portions not '
        'inherited.',
    'Raw cucumber with peel; cultivar unspecified. Portions not inherited.',
    'Red ripe raw tomato; year-round average; cultivar unspecified. Portions '
        'not inherited.',
    'Generic cabbage; boiled, drained, without salt; subtype and color '
        'unspecified. Portions not inherited.',
    'Olive oil for salad or cooking; grade and refining method unspecified; '
        'no volume conversion or portions inherited.',
    'Smooth peanut butter without salt; added sugar, stabilizer, and '
        'added-oil formulation unspecified. Portions not inherited.',
  ];

  test('starter manifest exactly binds all accepted production evidence', () {
    final manifestSource = File(manifestPath).readAsStringSync();
    final manifest = _object(jsonDecode(manifestSource));
    final items = _objects(manifest['items']);
    final lexemes = scanJsonNumberLexemes(manifestSource, manifest);
    final normalizer = PostgresFoodNormalizer.fromPinnedRules(
      File('vendor/postgresql/unaccent.rules').readAsStringSync(),
    );

    final selections = <int, Map<String, Object?>>{};
    final selectionDatasets = <int, Map<String, Object?>>{};
    final nutrientEntries = <int, Map<String, Object?>>{};
    for (var batch = 1; batch <= 5; batch += 1) {
      final suffix = batch.toString().padLeft(2, '0');
      final sourceDocument = _object(
        jsonDecode(
          File(
            '$researchRoot/source_selection.batch_$suffix.json',
          ).readAsStringSync(),
        ),
      );
      final nutrientDocument = _object(
        jsonDecode(
          File(
            '$researchRoot/nutrient_curation.batch_$suffix.json',
          ).readAsStringSync(),
        ),
      );
      final datasets = {
        for (final dataset in _objects(sourceDocument['datasets']))
          dataset['dataset_type']! as String: dataset,
      };
      for (final selection in _objects(sourceDocument['selections'])) {
        final candidate = selection['candidate_number']! as int;
        expect(selections.putIfAbsent(candidate, () => selection), selection);
        selectionDatasets[candidate] =
            datasets[selection['selected_data_type']]!;
      }

      final topReview = _object(nutrientDocument['review']);
      expect(topReview, {
        'status': 'reviewed',
        'disposition': 'accepted',
        'reviewer_role': 'project_owner',
        'reviewed_at': reviewedAt,
        'rationale':
            'Independent verification against the pinned USDA archives '
            'confirmed the selected FDC record, required nutrient rows, and '
            'exact committed numeric tokens. Metadata-presence states, the '
            'approved energy-selection policy, and zero classifications were '
            'reviewed across all five batches. Cross-batch validation passed. '
            'No rounding, derivation, interpolation, or cross-record '
            'substitution was used.',
      });
      for (final entry in _objects(nutrientDocument['entries'])) {
        final candidate = entry['candidate_number']! as int;
        expect(nutrientEntries.putIfAbsent(candidate, () => entry), entry);
        expect(entry['curation_status'], 'reviewed');
        final review = _object(entry['review']);
        expect(review['status'], 'reviewed');
        expect(review['disposition'], 'accepted');
        expect(review['reviewer_role'], 'project_owner');
        expect(review['reviewed_at'], reviewedAt);
      }
    }

    expect(manifest['schema_version'], 1);
    expect(manifest['catalog_version'], '4d3c-reviewed-v1');
    expect(manifest['catalog_status'], 'curation');
    expect(manifest['waivers'], isEmpty);
    expect(items, hasLength(40));
    expect(selections, hasLength(40));
    expect(nutrientEntries, hasLength(40));

    final normalizedNames = <String>{};
    final fdcIds = <String>{};
    var reviewedManifestItems = 0;
    final dualEnergyCandidates = {1, 18, 35, 36};
    for (var index = 0; index < items.length; index += 1) {
      final candidate = index + 1;
      final item = items[index];
      final selection = selections[candidate]!;
      final sourceDataset = selectionDatasets[candidate]!;
      final nutrientEntry = nutrientEntries[candidate]!;
      final source = _object(item['source']);
      final evidence = _object(source['evidence']);
      final licenseReview = _object(source['license_review']);
      final nutrition = _object(item['nutrition']);
      final rawValues = _object(nutrition['raw_source_values']);
      final review = _object(item['review']);
      final nutrientRows = _objects(nutrientEntry['nutrients']);
      final selectedRows = nutrientRows.where((row) => row['selected'] == true);
      final selectedByRole = {
        for (final row in selectedRows) row['role']! as String: row,
      };
      final fdcId = expectedFdcIds[index];
      final key = 'starter-v1-c${candidate.toString().padLeft(2, '0')}';

      expect(item['catalog_key'], key);
      expect(item['item_version'], '1');
      expect(item['display_name'], expectedNames[index]);
      expect(item['preparation_state'], expectedPreparations[index]);
      expect(item['coverage_group'], expectedGroups[index]);
      expect(item['brand'], isNull);
      expect(item['aliases'], isEmpty);
      expect(item['default_portion_applicable'], isFalse);
      expect(item['portions'], isEmpty);
      expect(item['mixed_dish'], isFalse);
      expect(item['recipe'], isNull);

      final name = item['display_name']! as String;
      expect(unicode.nfc(name), name);
      final normalized = normalizer.normalize(name);
      expect(normalized.releaseSafe, isTrue);
      expect(normalized.value, expectedNormalizedNames[index]);
      expect(normalizedNames.add(normalized.value), isTrue);

      expect(selection['selected_fdc_id'], fdcId);
      expect(nutrientEntry['selected_fdc_id'], fdcId);
      expect(nutrientEntry['source_selection_candidate_number'], candidate);
      expect(fdcIds.add(fdcId), isTrue);
      expect(source['type'], 'usda_fdc');
      expect(source['reference'], 'fdc:$fdcId');
      expect(source['version'], selection['source_release']);
      expect(source['retrieved_on'], sourceDataset['retrieved_on_utc']);
      expect(
        source['publication_date'],
        nutrientEntry['food_publication_date'],
      );
      expect(
        source['publication_date'],
        _object(selection['available_source_dates'])['record_publication_date'],
      );
      expect(source['license_classification'], 'public_domain');
      expect(source['license_note'], licenseNote);
      expect(source['attribution'], attribution);
      expect(
        source['dataset_type'],
        nutrientEntry['dataset'] == 'Foundation Foods'
            ? 'foundation'
            : 'sr_legacy',
      );
      expect(source['manufacturer_product_reference'], isNull);
      final locator =
          '${sourceDataset['official_download_url']}#'
          '${sourceDataset['json_root']}/fdcId=$fdcId';
      expect(evidence['locator'], locator);
      expect(evidence['sha256'], sourceDataset['archive_sha256']);
      expect(evidence['sha256'], nutrientEntry['archive_sha256']);
      expect(licenseReview, {
        'decision': 'public_domain_approved',
        'reviewer_role': 'project_owner',
        'reviewed_at': reviewedAt,
      });

      expect(selectedByRole.keys.toSet(), {
        'energy',
        'carbohydrate',
        'protein',
        'fat',
      });
      for (final row in nutrientRows) {
        expect(row['source_fdc_id'], fdcId);
      }
      final energyDecision = _object(nutrientEntry['energy_decision']);
      final energyRows = nutrientRows
          .where((row) => row['role'] == 'energy')
          .toList();
      final selectedEnergy = selectedByRole['energy']!;
      if (dualEnergyCandidates.contains(candidate)) {
        expect(energyDecision['selected_id'], 2048);
        expect(selectedEnergy['nutrient_id'], 2048);
        final general = energyRows.singleWhere(
          (row) => row['nutrient_id'] == 2047,
        );
        expect(general['selected'], isFalse);
        expect(
          general['amount_lexeme'],
          isNot(selectedEnergy['amount_lexeme']),
        );
      } else {
        expect(energyRows, hasLength(1));
        expect(energyDecision['selected_id'], 1008);
        expect(selectedEnergy['nutrient_id'], 1008);
      }

      const manifestFields = {
        'energy': 'calories_per_100g',
        'carbohydrate': 'carbohydrate_per_100g',
        'protein': 'protein_per_100g',
        'fat': 'fat_per_100g',
      };
      const rawFields = {
        'energy': 'calories',
        'carbohydrate': 'carbohydrate',
        'protein': 'protein',
        'fat': 'fat',
      };
      final digestValues = <String, ExactDecimal>{};
      for (final role in manifestFields.keys) {
        final amount = selectedByRole[role]!['amount_lexeme']! as String;
        final manifestField = manifestFields[role]!;
        final rawField = rawFields[role]!;
        expect(lexemes['\$.items[$index].nutrition.$manifestField'], amount);
        expect(
          lexemes['\$.items[$index].nutrition.raw_source_values.$rawField'],
          amount,
        );
        expect(
          nutrition[manifestField].toString(),
          num.parse(amount).toString(),
        );
        expect(rawValues[rawField].toString(), num.parse(amount).toString());
        digestValues[rawField] = ExactDecimal.parse(amount);
      }
      expect(nutrition['declaration_basis'], 'per_100g');
      expect(nutrition['nutrition_estimated'], isFalse);
      expect(rawValues['basis'], 'per_100g');
      expect(rawValues['serving_grams'], isNull);
      expect(
        item['nutrition_digest'],
        canonicalNutritionDigest(key, '1', digestValues),
      );

      expect(review['status'], 'reviewed');
      expect(review['reviewed_at'], manifestReviewedAt);
      expect(review['published_at'], isNull);
      expect(review['retired_at'], isNull);
      expect(review['reviewer_role'], 'project_owner');
      reviewedManifestItems += 1;
      final expectedNote =
          'Candidate $candidate; FDC $fdcId; USDA '
          '"${nutrientEntry['exact_usda_description']}". Retained: '
          '${qualifierSummaries[index]} Evidence $locator; SHA-256 '
          '${evidence['sha256']}. No aliases or household portions.';
      expect(review['curator_note'], expectedNote);
      expect(
        (review['curator_note']! as String).length,
        lessThanOrEqualTo(500),
      );
    }

    expect(fdcIds, hasLength(40));
    expect(normalizedNames, hasLength(40));
    expect(reviewedManifestItems, 40);

    final schema = _object(jsonDecode(File(schemaPath).readAsStringSync()));
    final report = FoodCatalogValidator(
      schema: schema,
      normalizer: normalizer,
      validationDate: DateTime.utc(2026, 10, 6),
    ).validateJson(manifestSource);
    expect(report.structurallyValid, isTrue);
    expect(report.errorCount, 0);
    expect(report.warningCount, 3);
    expect(report.releaseReady, isFalse);
    expect(report.catalogStatus, 'curation');
    expect(report.coverage, {
      'fitness_basic': 23,
      'vietnamese': 10,
      'western': 7,
    });
    expect(
      report.diagnostics.map((diagnostic) => diagnostic.code),
      everyElement('coverage.below_soft_target'),
    );
    expect(report.diagnostics.map((diagnostic) => diagnostic.path).toSet(), {
      r'$.soft_targets.fitness_basic',
      r'$.soft_targets.vietnamese',
      r'$.soft_targets.western',
    });
  });
}
