import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'barcode_shortcut.dart';
import 'food_diary.dart';
import 'private_food.dart';

const retailAsset = 'data/food_catalog/m6/retail_vn.json';

final retailCatalogProvider = FutureProvider(
  (ref) async => parseRetailCatalog(await rootBundle.loadString(retailAsset)),
);

Map<String, PrivateFood> parseRetailCatalog(String contents) {
  final data = jsonDecode(contents) as Map<String, dynamic>;
  final products = <String, PrivateFood>{};
  for (final row in data['products'] as List) {
    final code = row['code'] as String;
    final key = canonicalGtin(code);
    final weight = row['packGrams'] as int?;
    if (key == null || code.length != 13 || products.containsKey(key)) {
      throw const FormatException('Mã sản phẩm sai hoặc trùng.');
    }
    products[key] = PrivateFood(
      name: row['name'] as String,
      brand: row['brand'] as String,
      code: code,
      byServing: false,
      values: FoodNutrition((row['per100g'] as Map).cast<String, String>()),
      label: weight == null ? '' : 'Cả sản phẩm',
      grams: (weight ?? 100).toString(),
    );
  }
  return Map.unmodifiable(products);
}
