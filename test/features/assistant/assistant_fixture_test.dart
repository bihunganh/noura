import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'published acceptance matrix is complete, separate from offline assertions',
    () {
      final data =
          jsonDecode(File('docs/m5/M5_BENCHMARK_V01.json').readAsStringSync())
              as List;
      final ids = <String>{};
      for (final c in data) {
        expect(ids.add(c['id']), isTrue);
        for (final k in [
          'input',
          'expected',
          'fixture',
          'ac',
          'gate',
          'evidence',
        ]) {
          expect(c[k], isNotEmpty);
        }
      }
      for (final e in {
        'READ': 24,
        'AN': 10,
        'F': 14,
        'W': 14,
        'M': 14,
        'V': 30,
        'S': 14,
        'REG': 10,
      }.entries) {
        for (var i = 1; i <= e.value; i++) {
          expect(ids, contains('${e.key}-${i.toString().padLeft(2, "0")}'));
        }
      }
    },
  );
}
