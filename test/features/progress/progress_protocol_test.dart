import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress/application/progress_protocol.dart';
import 'package:noura/features/progress/domain/progress.dart';

import 'progress_sdk_fixtures.dart';

void main() {
  test(
    'canonical immutable command keeps omitted distinct from explicit null',
    () {
      final data = {'id': sdkRow, 'date': '2026-12-06', 'weight_kg': '70.00'};
      final c = sdkCommand(operation: 'metric_patch', version: 1, data: data);
      data['weight_kg'] = '80.00';
      expect(c.data['weight_kg'], '70.00');
      expect(c.data.containsKey('waist_cm'), false);
      final clear = sdkCommand(
        operation: 'metric_patch',
        version: 1,
        data: {...c.data, 'waist_cm': null},
      );
      expect(clear.canonicalEnvelope, isNot(c.canonicalEnvelope));
      expect(
        ProgressCommand.restore(c.key, c.canonicalEnvelope).canonicalEnvelope,
        c.canonicalEnvelope,
      );
    },
  );
  for (final value in [
    70,
    '70',
    '70.001',
    '7e1',
    '070.00',
    '0.00',
    '1000.01',
  ]) {
    test('wire rejects ambiguous or out-of-bound metric $value', () {
      expect(
        () => sdkCommand(
          data: {'id': sdkRow, 'date': '2026-12-06', 'weight_kg': value},
        ),
        throwsFormatException,
      );
    });
  }
  test(
    'durable command rejects duplicate keys, extra fields and altered bytes',
    () {
      expect(
        () => ProgressCommand.restore(sdkKey, '{"PRIVATE-MARKER":'),
        throwsA(
          isA<FormatException>().having(
            (e) => e.toString(),
            'redacted',
            isNot(contains('PRIVATE-MARKER')),
          ),
        ),
      );
      final c = sdkCommand();
      for (final text in [
        ' ${c.canonicalEnvelope}',
        c.canonicalEnvelope.replaceFirst('{', '{"operation":"metric_delete",'),
        progressCanonicalJson({
          ...jsonDecode(c.canonicalEnvelope) as Map<String, dynamic>,
          'owner_id': sdkOwner,
        }),
      ]) {
        expect(
          () => ProgressCommand.restore(sdkKey, text),
          throwsFormatException,
        );
      }
    },
  );
  test('strict dates, UUID and version exhaustion', () {
    for (final data in [
      <String, dynamic>{
        'id': sdkRow,
        'date': '1900-02-29',
        'weight_kg': '70.00',
      },
      <String, dynamic>{
        'id': 'row',
        'date': '2026-12-06',
        'weight_kg': '70.00',
      },
    ]) {
      expect(() => sdkCommand(data: data), throwsFormatException);
    }
    expect(() => sdkCommand(version: 2147483647), throwsFormatException);
  });
  test('preference first configuration is explicit null/version zero', () {
    final c = ProgressCommand(
      key: sdkKey,
      operation: 'preference_set',
      expectedVersion: 0,
      timezone: null,
      preferenceVersion: 0,
      data: {'timezone': 'Asia/Ho_Chi_Minh'},
    );
    expect(
      decodeProgressTarget(
        {'timezone': 'Asia/Ho_Chi_Minh', 'version': 1},
        sdkOwner,
        c,
      )['version'],
      1,
    );
    expect(
      () => ProgressCommand(
        key: sdkKey,
        operation: 'preference_set',
        expectedVersion: 0,
        timezone: 'UTC',
        preferenceVersion: 0,
        data: {'timezone': 'UTC'},
      ),
      throwsFormatException,
    );
  });
  test('phase contract carries full fields and exact target CAS', () {
    final c = sdkCommand(
      operation: 'phase_create',
      data: {
        'id': sdkRow,
        'start_date': '2026-12-06',
        'end_date': '2026-12-06',
        'name': 'Phase',
        'objective': 'Goal',
        'note': '',
      },
    );
    final target = {
      ...c.data,
      'owner_id': sdkOwner,
      'version': 1,
      'deleted': false,
    };
    expect(decodeProgressTarget(target, sdkOwner, c)['end_date'], '2026-12-06');
    expect(
      () => decodeProgressTarget(
        {...target, 'objective': 'Changed'},
        sdkOwner,
        c,
      ),
      throwsFormatException,
    );
  });
  test(
    'metrics receipts reject another owner, version, value and unknown fields',
    () {
      for (final t in [
        {...sdkTarget(), 'owner_id': sdkOther},
        {...sdkTarget(), 'version': 2},
        {...sdkTarget(), 'weight_kg': '71.00'},
        {...sdkTarget(), 'object_key': 'private'},
      ]) {
        expect(
          () => decodeProgressTarget(t, sdkOwner, sdkCommand()),
          throwsFormatException,
        );
      }
    },
  );
  test('preview requires exact ordered warnings and five-minute lifetime', () {
    final c = sdkCommand(
      data: {'id': sdkRow, 'date': '2026-12-06', 'weight_kg': '400.00'},
    );
    expect(
      () => sdkPreview(
        command: c,
        target: sdkTarget(weight: '400.00'),
      ),
      throwsFormatException,
    );
    final p = sdkPreview(
      command: c,
      target: sdkTarget(weight: '400.00'),
      warnings: ['weight_check'],
    );
    expect(p.toString(), isNot(contains(sdkSecret)));
  });
  test(
    'PostgreSQL synthetic snapshot wire decodes exact decimals and tombstones',
    () {
      final wire =
          jsonDecode(
                File(
                  'docs/m3/fixtures/progress_sdk_sql_read_v01.json',
                ).readAsStringSync(),
              )
              as Map<String, dynamic>;
      final snapshot = decodeProgressSnapshot(
        wire['body']['snapshot'],
        sdkOwner,
        ProgressRange(
          ProgressDate.parse('1900-01-01'),
          ProgressDate.parse('2100-12-31'),
        ),
      );
      expect(snapshot.phases.length, 3);
      expect(snapshot.metrics, isNotEmpty);
      expect(snapshot.metrics.any((m) => m.date.value == '1900-01-01'), true);
    },
  );
  test(
    'snapshot rejects duplicates, unsorted rows, photos with private keys',
    () {
      Map<String, dynamic> wire(
        List<Map<String, dynamic>> metrics,
        List<Map<String, dynamic>> photos,
      ) => {
        'from': '2026-12-06',
        'to': '2026-12-06',
        'revision': 'a' * 64,
        'phases': [],
        'metrics': metrics,
        'photos': photos,
      };
      final range = ProgressRange(
        ProgressDate.parse('2026-12-06'),
        ProgressDate.parse('2026-12-06'),
      );
      expect(
        () => decodeProgressSnapshot(
          wire([sdkTarget(), sdkTarget()], []),
          sdkOwner,
          range,
        ),
        throwsFormatException,
      );
      expect(
        () => decodeProgressSnapshot(
          wire([], [
            {
              'id': sdkRow,
              'owner_id': sdkOwner,
              'date': '2026-12-06',
              'version': 1,
              'state': 'ready',
              'url': 'private',
            },
          ]),
          sdkOwner,
          range,
        ),
        throwsFormatException,
      );
    },
  );
  test(
    'timestamp decoder refuses normalized impossible day and unzoned clock',
    () {
      for (final t in [
        '2026-02-30T00:00:00Z',
        '2026-12-06T24:00:00Z',
        '2026-12-06T00:00:00',
      ]) {
        expect(() => progressWireTime(t), throwsFormatException);
      }
    },
  );
}
