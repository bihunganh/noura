import '../features/food_logging/domain/food_diary.dart';

final class DevelopmentCatalogReader implements CatalogReader {
  DevelopmentCatalogReader(this.foods, {this.searchProvenance = true});
  final List<FoodBasis> foods;
  final bool searchProvenance;

  @override
  Future<List<FoodBasis>> search(String query) async {
    final needle = _normalize(query.trim());
    final found = foods.where((food) {
      final source = searchProvenance ? food.provenanceJson : '';
      return _normalize(
        '${food.name} ${food.preparation} $source',
      ).contains(needle);
    }).toList();
    found.sort((a, b) => a.key.compareTo(b.key));
    return found;
  }
}

// Bounded fixture search, not a replacement for backend normalization/ranking.
String _normalize(String text) {
  var result = text.toLowerCase();
  const groups = {
    'a': 'àáạảãâầấậẩẫăằắặẳẵ',
    'e': 'èéẹẻẽêềếệểễ',
    'i': 'ìíịỉĩ',
    'o': 'òóọỏõôồốộổỗơờớợởỡ',
    'u': 'ùúụủũưừứựửữ',
    'y': 'ỳýỵỷỹ',
    'd': 'đ',
  };
  for (final group in groups.entries) {
    for (final rune in group.value.runes) {
      result = result.replaceAll(String.fromCharCode(rune), group.key);
    }
  }
  return result.replaceAll(RegExp('[\u0300-\u036f]'), '');
}
