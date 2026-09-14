final class ExactDecimal implements Comparable<ExactDecimal> {
  const ExactDecimal._(this.coefficient, this.scale, this.negativeZero);

  factory ExactDecimal.parse(String lexeme) {
    if (!RegExp(r'^-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?$').hasMatch(lexeme)) {
      throw const FormatException('Expected a plain JSON decimal number.');
    }
    final negative = lexeme.startsWith('-');
    final unsigned = negative ? lexeme.substring(1) : lexeme;
    final dot = unsigned.indexOf('.');
    final scale = dot < 0 ? 0 : unsigned.length - dot - 1;
    final digits = dot < 0 ? unsigned : unsigned.replaceFirst('.', '');
    var coefficient = BigInt.parse(digits);
    if (negative) coefficient = -coefficient;
    return ExactDecimal._(
      coefficient,
      scale,
      negative && coefficient == BigInt.zero,
    );
  }

  factory ExactDecimal.fromInt(int value) =>
      ExactDecimal._(BigInt.from(value), 0, false);

  final BigInt coefficient;
  final int scale;
  final bool negativeZero;

  bool get isZero => coefficient == BigInt.zero;
  bool get isNegative => coefficient.isNegative || negativeZero;
  bool get isPositive => coefficient > BigInt.zero;

  ExactDecimal operator +(ExactDecimal other) {
    final common = scale > other.scale ? scale : other.scale;
    return ExactDecimal._(
      _scaled(common) + other._scaled(common),
      common,
      false,
    ).normalized();
  }

  ExactDecimal operator -(ExactDecimal other) =>
      this + ExactDecimal._(-other.coefficient, other.scale, false);

  ExactDecimal operator *(ExactDecimal other) => ExactDecimal._(
    coefficient * other.coefficient,
    scale + other.scale,
    false,
  ).normalized();

  ExactDecimal normalized() {
    var value = coefficient;
    var places = scale;
    while (places > 0 && value.remainder(BigInt.from(10)) == BigInt.zero) {
      value ~/= BigInt.from(10);
      places -= 1;
    }
    return ExactDecimal._(value, places, negativeZero && value == BigInt.zero);
  }

  ExactDecimal abs() => ExactDecimal._(coefficient.abs(), scale, false);

  ExactDecimal divideToScale(ExactDecimal divisor, {required int resultScale}) {
    if (divisor.isZero) throw UnsupportedError('Division by zero.');
    var numerator = coefficient * _pow10(divisor.scale + resultScale);
    final denominator = divisor.coefficient * _pow10(scale);
    final negative = numerator.isNegative != denominator.isNegative;
    numerator = numerator.abs();
    final positiveDenominator = denominator.abs();
    var quotient = numerator ~/ positiveDenominator;
    final remainder = numerator.remainder(positiveDenominator);
    // PostgreSQL numeric rounds ties away from zero.
    if (remainder * BigInt.two >= positiveDenominator) quotient += BigInt.one;
    if (negative) quotient = -quotient;
    return ExactDecimal._(quotient, resultScale, false).normalized();
  }

  int get fractionalDigits => scale;

  BigInt _scaled(int targetScale) => coefficient * _pow10(targetScale - scale);

  @override
  int compareTo(ExactDecimal other) {
    final common = scale > other.scale ? scale : other.scale;
    return _scaled(common).compareTo(other._scaled(common));
  }

  @override
  bool operator ==(Object other) =>
      other is ExactDecimal &&
      compareTo(other) == 0 &&
      negativeZero == other.negativeZero;

  @override
  int get hashCode =>
      Object.hash(normalized().coefficient, normalized().scale, negativeZero);

  @override
  String toString() {
    final negative = coefficient.isNegative || negativeZero;
    var digits = coefficient.abs().toString();
    if (scale > 0) {
      digits = digits.padLeft(scale + 1, '0');
      digits =
          '${digits.substring(0, digits.length - scale)}.${digits.substring(digits.length - scale)}';
    }
    return negative ? '-$digits' : digits;
  }
}

BigInt _pow10(int exponent) => BigInt.from(10).pow(exponent);

Map<String, String> scanJsonNumberLexemes(String source, Object? decoded) {
  final tokens = <String>[];
  var index = 0;
  while (index < source.length) {
    final unit = source.codeUnitAt(index);
    if (unit == 0x22) {
      index += 1;
      while (index < source.length) {
        final current = source.codeUnitAt(index++);
        if (current == 0x5c) {
          index += 1;
        } else if (current == 0x22) {
          break;
        }
      }
      continue;
    }
    final startsNumber = unit == 0x2d || (unit >= 0x30 && unit <= 0x39);
    if (!startsNumber) {
      index += 1;
      continue;
    }
    final start = index++;
    while (index < source.length &&
        RegExp(r'[0-9.eE+\-]').hasMatch(source[index])) {
      index += 1;
    }
    tokens.add(source.substring(start, index));
  }

  final result = <String, String>{};
  var tokenIndex = 0;
  void visit(Object? value, String path) {
    if (value is num) {
      if (tokenIndex >= tokens.length) {
        throw const FormatException('JSON numeric lexeme traversal mismatch.');
      }
      result[path] = tokens[tokenIndex++];
    } else if (value is List) {
      for (var i = 0; i < value.length; i += 1) {
        visit(value[i], '$path[$i]');
      }
    } else if (value is Map) {
      for (final entry in value.entries) {
        visit(entry.value, '$path.${entry.key}');
      }
    }
  }

  visit(decoded, r'$');
  if (tokenIndex != tokens.length) {
    throw const FormatException('JSON numeric lexeme traversal mismatch.');
  }
  return result;
}
