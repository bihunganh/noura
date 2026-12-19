import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Accept printed GTIN formats. The check digit does not certify a product.
String? canonicalGtin(String text) {
  final code = text.trim().replaceAll(' ', '');
  if (!const {8, 12, 13, 14}.contains(code.length) ||
      !RegExp(r'^[0-9]+$').hasMatch(code) ||
      RegExp(r'^0+$').hasMatch(code)) {
    return null;
  }
  var sum = 0;
  for (int i = 0; i < code.length; i++) {
    sum += (code.codeUnitAt(code.length - i - 1) - 48) * (i.isEven ? 1 : 3);
  }
  return sum % 10 == 0 ? code.padLeft(14, '0') : null;
}

String? shortcutKeyword(String text) {
  final word = text.trim();
  if (word.runes.length > 80 ||
      !RegExp(r'\p{L}', unicode: true).hasMatch(word) ||
      RegExp(r'\d(?: *\d){7}|[\x00-\x1f\x7f]').hasMatch(word)) {
    return null;
  }
  return word;
}

String shortcutKey(String owner, String code) {
  final normalized = canonicalGtin(code);
  if (normalized == null || owner.trim().isEmpty) {
    throw const FormatException('Thiếu tài khoản hoặc mã chưa đúng.');
  }
  return sha256
      .convert(utf8.encode(jsonEncode(['noura-gtin-v1', owner, normalized])))
      .toString();
}

abstract interface class ShortcutBook {
  Future<String?> read(String key);
  Future<void> save(String key, String keyword);
  Future<void> forget(String key);
}
