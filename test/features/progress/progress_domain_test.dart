import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress/domain/progress.dart';

ProgressDate date(String value) => ProgressDate.parse(value);
final whole = ProgressRange(date('1900-01-01'), date('2100-12-31'));

ProgressDailyMetric metric(
  Map<String, dynamic> row, {
  String? owner,
  String? day,
}) => ProgressDailyMetric(
  id: row['id'],
  ownerId: owner ?? row['owner'],
  date: date(day ?? row['date']),
  timezoneSnapshot: 'UTC',
  version: row['version'] ?? 1,
  deleted: row['deleted'] ?? false,
  weight: row['weight_kg'] == null
      ? null
      : ProgressValue.parse(row['weight_kg']),
  waist: row['waist_cm'] == null ? null : ProgressValue.parse(row['waist_cm']),
);

ProgressGoalPhase phase(Map<String, dynamic> row) => ProgressGoalPhase(
  id: row['id'],
  ownerId: row['owner'],
  name: 'Giai đoạn',
  objective: 'Theo dõi',
  version: 1,
  deleted: row['deleted'] ?? false,
  range: ProgressRange(date(row['start']), date(row['end'])),
);

void main() {
  final fixture =
      jsonDecode(
            File('docs/m3/fixtures/progress_m3_v01.json').readAsStringSync(),
          )
          as Map<String, dynamic>;
  final cases = fixture['cases'] as Map<String, dynamic>;
  final rows = (fixture['metrics'] as List).cast<Map<String, dynamic>>();
  final photos = (fixture['photos'] as List).cast<Map<String, dynamic>>();
  ProgressSnapshot snapshot(String owner) => ProgressSnapshot(
    ownerId: owner,
    range: whole,
    revision: 'fixture',
    phases: [],
    metrics: rows
        .where((row) => row['owner'] == owner)
        .map((row) => metric(row))
        .toList(),
    photos: photos
        .where((row) => row['owner'] == owner)
        .map(
          (row) => ProgressPhoto(
            id: row['id'],
            ownerId: owner,
            date: date(row['date']),
            version: 1,
            state: ProgressPhotoState.values.byName(
              row['state'] == 'delete_pending' ? 'deletePending' : row['state'],
            ),
          ),
        )
        .toList(),
  );

  for (final c in cases['phase']) {
    test('fixture ${c['id']}', () {
      String actual;
      try {
        actual =
            progressPhaseConflicts(
              phase(c['candidate']),
              (c['existing'] as List).map((r) => phase(r)),
            )
            ? 'overlap'
            : 'allowed';
      } on FormatException {
        actual = 'invalid_order';
      }
      expect(actual, c['expected']);
    });
  }
  for (final c in cases['daily_identity']) {
    test('fixture ${c['id']}', () {
      final left = metric(
        {'id': 'l', 'weight_kg': '70'},
        owner: c['left']['owner'],
        day: c['left']['date'],
      );
      final right = metric(
        {'id': 'r', 'weight_kg': '71'},
        owner: c['right']['owner'],
        day: c['right']['date'],
      );
      expect(
        left.ownerId == right.ownerId && left.date == right.date,
        c['same_record'],
      );
    });
  }
  for (final c in cases['daily_commands']) {
    test('fixture ${c['id']}', () {
      final command = c['command'];
      final patch =
          (command['patch'] ?? <String, dynamic>{}) as Map<String, dynamic>;
      ProgressFieldInput field(String key) => !patch.containsKey(key)
          ? const ProgressFieldInput.unchanged()
          : patch[key] == null
          ? const ProgressFieldInput.clear()
          : ProgressFieldInput.set(patch[key]);
      final current = c['current'] == null
          ? null
          : metric(c['current'], owner: c['owner'], day: c['date']);
      try {
        final result = proposeProgressMetric(
          ownerId: c['owner'],
          createId: command['id'] ?? 'unused',
          date: date(c['date']),
          timezone: 'UTC',
          today: date('2026-12-20'),
          operation: ProgressMetricOperation.values.byName(
            command['operation'],
          ),
          expectedVersion: command['expected_version'],
          current: current,
          weight: field('weight_kg'),
          waist: field('waist_cm'),
        );
        expect(c['expected']['outcome'], 'saved');
        expect({
          'id': result.id,
          'weight_kg': result.weight?.decimal,
          'waist_cm': result.waist?.decimal,
          'version': result.version,
          'deleted': result.deleted,
        }, c['expected']['record']);
      } on ProgressConflict {
        expect(c['expected']['outcome'], 'conflict');
      } on FormatException {
        expect(c['expected']['outcome'], 'at_least_one_required');
      }
    });
  }
  for (final c in cases['comparison']) {
    test('fixture ${c['id']}', () {
      final expected = c['expected'];
      if (expected['status'] == 'distinct_dates_required') {
        expect(
          () => ProgressComparison.fromSnapshot(
            snapshot(c['owner']),
            date(c['dates'][0]),
            date(c['dates'][1]),
          ),
          throwsFormatException,
        );
        return;
      }
      final result = ProgressComparison.fromSnapshot(
        snapshot(c['owner']),
        date(c['dates'][0]),
        date(c['dates'][1]),
      );
      expect([result.start.value, result.end.value], expected['dates']);
      expect([
        result.startRecord?.id,
        result.endRecord?.id,
      ], expected['source_ids']);
      expect(
        result.weightDelta == null
            ? null
            : progressDecimal(result.weightDelta!),
        expected['weight_kg'],
      );
      expect(
        result.waistDelta == null ? null : progressDecimal(result.waistDelta!),
        expected['waist_cm'],
      );
    });
  }
  for (final c in cases['range']) {
    test('fixture ${c['id']}', () {
      final range = ProgressRange(date(c['range'][0]), date(c['range'][1]));
      final ids =
          snapshot(c['owner']).metrics
              .where((r) => range.contains(r.date))
              .map((r) => r.id)
              .toList()
            ..sort();
      expect(ids, c['expected_ids']);
    });
  }
  for (final c in cases['values']) {
    test('fixture ${c['id']}', () {
      if (c['expected'] == 'invalid') {
        expect(() => ProgressValue.parse(c['input']), throwsFormatException);
      } else {
        final value = ProgressValue.parse(c['input']);
        expect(
          value.needsWarning(
            c['unit'] == 'kg'
                ? ProgressMetricKind.weight
                : ProgressMetricKind.waist,
          ),
          c['expected'] == 'warning',
        );
      }
    });
  }
  for (final c in cases['photos']) {
    test('fixture ${c['id']}', () {
      final pair = progressPhotoPair(
        snapshot: snapshot(c['owner']),
        firstDate: date(c['dates'][0]),
        secondDate: date(c['dates'][1]),
        firstId: c['photo_ids'][0],
        secondId: c['photo_ids'][1],
      );
      expect(pair.map((p) => p.id), c['expected']['ids']);
    });
  }

  test('Gregorian dates reject normalization and out-of-window years', () {
    for (final input in [
      '1900-02-29',
      '2026-02-29',
      '2026-04-31',
      '2026-1-01',
      '1899-12-31',
      '2101-01-01',
      '2026-12-06T00:00Z',
    ]) {
      expect(() => date(input), throwsFormatException, reason: input);
    }
    expect(date('2000-02-29'), date('2000-02-29'));
    expect({date('2026-12-06'), date('2026-12-06')}, hasLength(1));
  });
  test('Exact hundredths and negative delta never use binary float', () {
    expect(
      ProgressValue.parse('0.1').hundredths +
          ProgressValue.parse('0.2').hundredths,
      30,
    );
    expect(progressDecimal(-1), '-0.01');
    expect(progressDecimal(0, signed: true), '0.00');
    expect(progressDecimal(1, signed: true), '+0.01');
  });
  test('No inherited365day write rule; future writes rejected', () {
    ProgressDailyMetric create(String day) => proposeProgressMetric(
      ownerId: 'A',
      createId: 'id',
      date: date(day),
      timezone: 'UTC',
      today: date('2026-12-06'),
      expectedVersion: 0,
      operation: ProgressMetricOperation.create,
      weight: const ProgressFieldInput.set('70'),
    );
    expect(create('1900-01-01').weight?.decimal, '70.00');
    expect(() => create('2026-12-07'), throwsFormatException);
  });
  test('Patching retains old timezone and cannot change owner/date', () {
    final current = metric(
      {'id': 'daily', 'weight_kg': '70'},
      owner: 'A',
      day: '2026-12-06',
    );
    ProgressDailyMetric patch(String owner, String day) =>
        proposeProgressMetric(
          ownerId: owner,
          createId: 'ignored',
          date: date(day),
          timezone: 'Asia/Ho_Chi_Minh',
          today: date('2026-12-06'),
          expectedVersion: 1,
          operation: ProgressMetricOperation.patch,
          current: current,
          waist: const ProgressFieldInput.set('80'),
        );
    expect(patch('A', '2026-12-06').timezoneSnapshot, 'UTC');
    expect(() => patch('B', '2026-12-06'), throwsA(isA<ProgressConflict>()));
    expect(() => patch('A', '2026-12-05'), throwsA(isA<ProgressConflict>()));
  });
  test(
    'Snapshots reject duplicates, cross-owner, out-of-range and overlap',
    () {
      final a = snapshot('A');
      ProgressSnapshot make({
        List<ProgressDailyMetric>? metrics,
        List<ProgressGoalPhase>? phases,
        List<ProgressPhoto>? photos,
      }) => ProgressSnapshot(
        ownerId: 'A',
        range: whole,
        revision: 'r',
        phases: phases ?? [],
        metrics: metrics ?? [],
        photos: photos ?? [],
      );
      expect(
        () => make(metrics: [a.metrics.first, a.metrics.first]),
        throwsFormatException,
      );
      expect(() => make(metrics: snapshot('B').metrics), throwsFormatException);
      expect(() => make(photos: snapshot('B').photos), throwsFormatException);
      final p = {
        'id': 'p',
        'owner': 'A',
        'start': '2026-12-01',
        'end': '2026-12-12',
      };
      expect(
        () => make(
          phases: [
            phase(p),
            phase({...p, 'id': 'p2'}),
          ],
        ),
        throwsFormatException,
      );
      expect(() => a.metrics.clear(), throwsUnsupportedError);
      expect(
        () => ProgressSnapshot(
          ownerId: 'A',
          range: ProgressRange(date('2026-12-01'), date('2026-12-06')),
          revision: 'r',
          phases: [],
          metrics: a.metrics,
          photos: [],
        ),
        throwsFormatException,
      );
    },
  );
  test('Metric version exhaustion cannot wrap or create a new row', () {
    final current = metric(
      {'id': 'daily', 'weight_kg': '70', 'version': 2147483647},
      owner: 'A',
      day: '2026-12-06',
    );
    expect(
      () => proposeProgressMetric(
        ownerId: 'A',
        createId: 'new',
        date: current.date,
        timezone: 'UTC',
        today: current.date,
        expectedVersion: 2147483647,
        operation: ProgressMetricOperation.patch,
        current: current,
      ),
      throwsA(isA<ProgressConflict>()),
    );
  });
}
