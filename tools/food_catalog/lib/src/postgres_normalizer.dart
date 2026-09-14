import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:unorm_dart/unorm_dart.dart' as unicode;

const postgresUnaccentCommit = 'ec3f6a6a7dd82a8ce455a0710ef75172f9f318d1';
const postgresUnaccentRulesSha256 =
    'faebd37d87480043c2898422b3c9e63d32ad6d026cc6898b6be9f9421f522463';

final class IdentityNormalization {
  const IdentityNormalization({
    required this.value,
    required this.releaseSafe,
    required this.reasonCode,
  });

  final String value;
  final bool releaseSafe;
  final String? reasonCode;
}

final class PostgresFoodNormalizer {
  PostgresFoodNormalizer._(this._rules);

  factory PostgresFoodNormalizer.fromPinnedRules(String source) {
    final digest = sha256.convert(utf8.encode(source)).toString();
    if (digest != postgresUnaccentRulesSha256) {
      throw const FormatException(
        'Pinned PostgreSQL unaccent rules failed integrity validation.',
      );
    }
    final rules = <String, String>{};
    for (final rawLine in const LineSplitter().convert(source)) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      final separator = line.indexOf(RegExp(r'\s'));
      if (separator < 0) {
        rules[line] = '';
        continue;
      }
      final key = line.substring(0, separator);
      var replacement = line.substring(separator).trim();
      if (replacement.startsWith('"') && replacement.endsWith('"')) {
        replacement = replacement
            .substring(1, replacement.length - 1)
            .replaceAll('""', '"');
      }
      rules[key] = replacement;
    }
    return PostgresFoodNormalizer._(rules);
  }

  final Map<String, String> _rules;

  IdentityNormalization normalize(String input) {
    if (_containsControl(input)) {
      return const IdentityNormalization(
        value: '',
        releaseSafe: false,
        reasonCode: 'identity.control_character',
      );
    }
    if (_containsNonAsciiWhitespace(input)) {
      return const IdentityNormalization(
        value: '',
        releaseSafe: false,
        reasonCode: 'identity.unproven_whitespace',
      );
    }
    var value = unicode.nfc(input);
    final output = StringBuffer();
    for (var offset = 0; offset < value.length;) {
      String? matched;
      String? replacement;
      for (final entry in _rules.entries) {
        if (value.startsWith(entry.key, offset) &&
            (matched == null || entry.key.length > matched.length)) {
          matched = entry.key;
          replacement = entry.value;
        }
      }
      if (matched != null) {
        output.write(replacement);
        offset += matched.length;
      } else {
        final rune = value.substring(offset).runes.first;
        output.writeCharCode(rune);
        offset += rune > 0xffff ? 2 : 1;
      }
    }
    // Preserve the applied database ordering: unaccent, explicit D-stroke,
    // lower, POSIX-ASCII whitespace collapse, trim.
    value = output.toString().replaceAll('Đ', 'D').replaceAll('đ', 'd');
    final unsupportedCase = value.runes.any(
      (rune) =>
          rune > 0x7f &&
          String.fromCharCode(rune).toLowerCase() != String.fromCharCode(rune),
    );
    final unsupportedUnicode = value.runes.any((rune) => rune > 0x7f);
    value = value.toLowerCase();
    value = value.replaceAll(RegExp(r'[ \t\n\r\f\v]+'), ' ').trim();
    return IdentityNormalization(
      value: value,
      releaseSafe: !unsupportedCase && !unsupportedUnicode,
      reasonCode: unsupportedCase || unsupportedUnicode
          ? 'identity.unproven_unicode'
          : null,
    );
  }
}

bool _containsControl(String value) =>
    value.runes.any((rune) => rune < 0x20 || (rune >= 0x7f && rune <= 0x9f));

bool _containsNonAsciiWhitespace(String value) => value.runes.any(
  (rune) => rune > 0x7f && RegExp(r'^\s$').hasMatch(String.fromCharCode(rune)),
);
