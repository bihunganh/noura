// DEVELOPMENT FIXTURE ONLY. Historical reviewed, unpublished starter subset.
// Copied from checkpoint 85e1565. Normal main.dart never imports this file.
import 'dart:convert';
import '../features/food_logging/domain/food_diary.dart';

List<FoodBasis> developmentFoods() => (jsonDecode(_fixture) as List)
    .map((value) => FoodBasis.fromJson(value as Map<String, dynamic>))
    .toList();

const _fixture = r'''
[
  {
    "key": "starter-v1-c01",
    "name": "Ức gà bỏ da, không xương, sống",
    "preparation": "raw, boneless, skinless",
    "item_version": "1",
    "catalog_version": "4d3c-reviewed-v1",
    "digest": "c9282958f3e21b38eac1114cb504e38ce7ed48f1086e93692fe11f95b64a108d",
    "provenance_json": "{\"type\":\"usda_fdc\",\"reference\":\"fdc:2646170\",\"version\":\"Foundation Foods, April 2026\",\"retrieved_on\":\"2026-09-16\",\"publication_date\":\"2023-10-26\",\"license_classification\":\"public_domain\",\"license_note\":\"USDA FoodData Central data is dedicated to the public domain under CC0 1.0. Attribution retained: U.S. Department of Agriculture, Agricultural Research Service, FoodData Central.\",\"attribution\":\"U.S. Department of Agriculture, Agricultural Research Service, FoodData Central\",\"dataset_type\":\"foundation\",\"manufacturer_product_reference\":null,\"evidence\":{\"locator\":\"https://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_foundation_food_json_2026-04-30.zip#FoundationFoods/fdcId=2646170\",\"sha256\":\"186e988ec542e913f51ef62b86a47758e8cdd0d1dc3889e7b055581f3c09c77a\"},\"license_review\":{\"decision\":\"public_domain_approved\",\"reviewer_role\":\"project_owner\",\"reviewed_at\":\"2026-09-25T15:26:48Z\"}}",
    "per_100g": {
      "kcal": "112",
      "protein": "22.5",
      "carb": "0.000",
      "fat": "1.93"
    }
  },
  {
    "key": "starter-v1-c02",
    "name": "Ức gà bỏ da, không xương, nướng chín",
    "preparation": "cooked, roasted, boneless, skinless",
    "item_version": "1",
    "catalog_version": "4d3c-reviewed-v1",
    "digest": "c7e9c3dedd47ee7b603556ee9180fda8e0863071395e1f7e3c06d12cdae9a765",
    "provenance_json": "{\"type\":\"usda_fdc\",\"reference\":\"fdc:171477\",\"version\":\"SR Legacy, April 2018\",\"retrieved_on\":\"2026-09-16\",\"publication_date\":\"2019-04-01\",\"license_classification\":\"public_domain\",\"license_note\":\"USDA FoodData Central data is dedicated to the public domain under CC0 1.0. Attribution retained: U.S. Department of Agriculture, Agricultural Research Service, FoodData Central.\",\"attribution\":\"U.S. Department of Agriculture, Agricultural Research Service, FoodData Central\",\"dataset_type\":\"sr_legacy\",\"manufacturer_product_reference\":null,\"evidence\":{\"locator\":\"https://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_sr_legacy_food_json_2018-04.zip#SRLegacyFoods/fdcId=171477\",\"sha256\":\"0fe8ae486a2c8eb42cb96413f058deb51863a46c8fb8eeb4b1fb45006dd338ef\"},\"license_review\":{\"decision\":\"public_domain_approved\",\"reviewer_role\":\"project_owner\",\"reviewed_at\":\"2026-09-25T15:26:48Z\"}}",
    "per_100g": {
      "kcal": "165",
      "protein": "31.0",
      "carb": "0.000",
      "fat": "3.57"
    }
  },
  {
    "key": "starter-v1-c04",
    "name": "Trứng gà nguyên quả, luộc chín",
    "preparation": "cooked, hard-boiled",
    "item_version": "1",
    "catalog_version": "4d3c-reviewed-v1",
    "digest": "8aeeb8c415fba77d8a45980fd2da31a20350afe318f2112e5455afeb28b1bdd3",
    "provenance_json": "{\"type\":\"usda_fdc\",\"reference\":\"fdc:173424\",\"version\":\"SR Legacy, April 2018\",\"retrieved_on\":\"2026-09-16\",\"publication_date\":\"2019-04-01\",\"license_classification\":\"public_domain\",\"license_note\":\"USDA FoodData Central data is dedicated to the public domain under CC0 1.0. Attribution retained: U.S. Department of Agriculture, Agricultural Research Service, FoodData Central.\",\"attribution\":\"U.S. Department of Agriculture, Agricultural Research Service, FoodData Central\",\"dataset_type\":\"sr_legacy\",\"manufacturer_product_reference\":null,\"evidence\":{\"locator\":\"https://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_sr_legacy_food_json_2018-04.zip#SRLegacyFoods/fdcId=173424\",\"sha256\":\"0fe8ae486a2c8eb42cb96413f058deb51863a46c8fb8eeb4b1fb45006dd338ef\"},\"license_review\":{\"decision\":\"public_domain_approved\",\"reviewer_role\":\"project_owner\",\"reviewed_at\":\"2026-09-25T15:26:48Z\"}}",
    "per_100g": {
      "kcal": "155",
      "protein": "12.6",
      "carb": "1.12",
      "fat": "10.6"
    }
  },
  {
    "key": "starter-v1-c16",
    "name": "Cơm gạo trắng hạt dài, không tăng cường vi chất, nấu chín, không muối",
    "preparation": "cooked, unenriched, without salt",
    "item_version": "1",
    "catalog_version": "4d3c-reviewed-v1",
    "digest": "094b262ebe098d611445e20c0852636ca4a774423901653cdc9ba87f9271d76b",
    "provenance_json": "{\"type\":\"usda_fdc\",\"reference\":\"fdc:169757\",\"version\":\"SR Legacy, April 2018\",\"retrieved_on\":\"2026-09-16\",\"publication_date\":\"2019-04-01\",\"license_classification\":\"public_domain\",\"license_note\":\"USDA FoodData Central data is dedicated to the public domain under CC0 1.0. Attribution retained: U.S. Department of Agriculture, Agricultural Research Service, FoodData Central.\",\"attribution\":\"U.S. Department of Agriculture, Agricultural Research Service, FoodData Central\",\"dataset_type\":\"sr_legacy\",\"manufacturer_product_reference\":null,\"evidence\":{\"locator\":\"https://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_sr_legacy_food_json_2018-04.zip#SRLegacyFoods/fdcId=169757\",\"sha256\":\"0fe8ae486a2c8eb42cb96413f058deb51863a46c8fb8eeb4b1fb45006dd338ef\"},\"license_review\":{\"decision\":\"public_domain_approved\",\"reviewer_role\":\"project_owner\",\"reviewed_at\":\"2026-09-25T15:26:48Z\"}}",
    "per_100g": {
      "kcal": "130",
      "protein": "2.69",
      "carb": "28.2",
      "fat": "0.280"
    }
  },
  {
    "key": "starter-v1-c26",
    "name": "Chuối chín hoặc hơi chín, tươi",
    "preparation": "raw, peeled, ripe or slightly ripe",
    "item_version": "1",
    "catalog_version": "4d3c-reviewed-v1",
    "digest": "01b88eeee55f50639fb0b99cde6391483c28a602664cc069441acf864560e9f6",
    "provenance_json": "{\"type\":\"usda_fdc\",\"reference\":\"fdc:1105314\",\"version\":\"Foundation Foods, April 2026\",\"retrieved_on\":\"2026-09-16\",\"publication_date\":\"2020-04-01\",\"license_classification\":\"public_domain\",\"license_note\":\"USDA FoodData Central data is dedicated to the public domain under CC0 1.0. Attribution retained: U.S. Department of Agriculture, Agricultural Research Service, FoodData Central.\",\"attribution\":\"U.S. Department of Agriculture, Agricultural Research Service, FoodData Central\",\"dataset_type\":\"foundation\",\"manufacturer_product_reference\":null,\"evidence\":{\"locator\":\"https://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_foundation_food_json_2026-04-30.zip#FoundationFoods/fdcId=1105314\",\"sha256\":\"186e988ec542e913f51ef62b86a47758e8cdd0d1dc3889e7b055581f3c09c77a\"},\"license_review\":{\"decision\":\"public_domain_approved\",\"reviewer_role\":\"project_owner\",\"reviewed_at\":\"2026-09-25T15:26:48Z\"}}",
    "per_100g": {
      "kcal": "97.0",
      "protein": "0.740",
      "carb": "23.0",
      "fat": "0.290"
    }
  },
  {
    "key": "starter-v1-c39",
    "name": "Dầu ô liu dùng cho salad hoặc nấu ăn",
    "preparation": "as sold",
    "item_version": "1",
    "catalog_version": "4d3c-reviewed-v1",
    "digest": "a144222ffe12496e23372a0a9cd67a7eb15251078183a0eb96d7716641250a1b",
    "provenance_json": "{\"type\":\"usda_fdc\",\"reference\":\"fdc:171413\",\"version\":\"SR Legacy, April 2018\",\"retrieved_on\":\"2026-09-18\",\"publication_date\":\"2019-04-01\",\"license_classification\":\"public_domain\",\"license_note\":\"USDA FoodData Central data is dedicated to the public domain under CC0 1.0. Attribution retained: U.S. Department of Agriculture, Agricultural Research Service, FoodData Central.\",\"attribution\":\"U.S. Department of Agriculture, Agricultural Research Service, FoodData Central\",\"dataset_type\":\"sr_legacy\",\"manufacturer_product_reference\":null,\"evidence\":{\"locator\":\"https://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_sr_legacy_food_json_2018-04.zip#SRLegacyFoods/fdcId=171413\",\"sha256\":\"0fe8ae486a2c8eb42cb96413f058deb51863a46c8fb8eeb4b1fb45006dd338ef\"},\"license_review\":{\"decision\":\"public_domain_approved\",\"reviewer_role\":\"project_owner\",\"reviewed_at\":\"2026-09-25T15:26:48Z\"}}",
    "per_100g": {
      "kcal": "884",
      "protein": "0.000",
      "carb": "0.000",
      "fat": "100"
    }
  }
]
''';
