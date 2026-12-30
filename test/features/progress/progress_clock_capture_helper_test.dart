import 'package:flutter_test/flutter_test.dart';
import '../../runtime/support/progress_clock_capture_helper.dart';

void main() {
  const run = '00000000-0000-4000-8000-000000000001';
  final samples = List.generate(
    3,
    (i) => {
      'sample_id': 'CP0${i + 1}',
      'sample_nonce': '00000000-0000-4000-8000-00000000000${i + 2}',
    },
  );
  late ClockCaptureEngine engine;
  var tick = 0, wall = 1000000;
  setUp(() {
    tick = 0;
    wall = 1000000;
    engine = ClockCaptureEngine(
      runId: run,
      instanceId: run,
      kind: clockSynthetic,
      runtimeHash: 'a' * 64,
      helperHash: 'b' * 64,
      samples: samples,
      processId: 42,
      frequency: 1000000,
      wall: () => wall,
      ticks: () => tick++,
    );
  });
  Map<String, dynamic> command(int n) => {
    'run_id': run,
    'seq': n + 1,
    'command': n.isEven ? 'BEFORE' : 'AFTER',
    'sample_id': samples[n ~/ 2]['sample_id'],
    'sample_nonce': samples[n ~/ 2]['sample_nonce'],
  };
  test('six ordered captures keep one identity and continuous counter', () {
    for (var i = 0; i < 6; i++) {
      final event = engine.apply(command(i));
      expect(event['seq'], i + 1);
      expect(event['pid'], 42);
      expect(event['kind'], clockSynthetic);
      expect(event['m_a_ticks'], i * 2);
      expect(event['m_b_ticks'], i * 2 + 1);
      expect(event['client_wall_utc_us'], wall);
      expect(event.keys.toSet(), {
        'protocol',
        'kind',
        'run_id',
        'instance_id',
        'pid',
        'frequency_hz',
        'runtime_sha256',
        'helper_sha256',
        'seq',
        'phase',
        'sample_id',
        'sample_nonce',
        'client_wall_utc_us',
        'm_a_ticks',
        'm_b_ticks',
      });
      wall += 1000;
    }
    expect(engine.sampleIndex, 3);
    expect(engine.pending, false);
    expect(() => engine.apply(command(0)), throwsA(isA<ClockCaptureFailure>()));
  });
  for (final key in ['run_id', 'seq', 'command', 'sample_id', 'sample_nonce']) {
    test('mismatched $key never consumes a capture', () {
      final c = command(0)..[key] = key == 'seq' ? 2 : 'private-sentinel';
      expect(() => engine.apply(c), throwsA(isA<ClockCaptureFailure>()));
      expect(engine.sequence, 0);
      expect(engine.sampleIndex, 0);
    });
  }
  test('unknown raw fields fail without serializing them', () {
    expect(
      () => engine.apply(command(0)..['raw_error'] = 'private-sentinel'),
      throwsA(isA<ClockCaptureFailure>()),
    );
    expect(
      const ClockCaptureFailure().toString().contains('private-sentinel'),
      false,
    );
  });
  test('duplicate BEFORE and AFTER are both rejected', () {
    engine.apply(command(0));
    expect(() => engine.apply(command(0)), throwsA(isA<ClockCaptureFailure>()));
    engine.apply(command(1));
    expect(() => engine.apply(command(1)), throwsA(isA<ClockCaptureFailure>()));
  });
  test('counter reversal is rejected', () {
    engine.apply(command(0));
    tick = 0;
    expect(() => engine.apply(command(1)), throwsA(isA<ClockCaptureFailure>()));
  });
  test('closed capture engine rejects more reads', () {
    engine.closed = true;
    expect(() => engine.apply(command(0)), throwsA(isA<ClockCaptureFailure>()));
  });
  test('wall readings are retained for independent quality validation', () {
    final a = engine.apply(command(0));
    wall = 0;
    final b = engine.apply(command(1));
    expect(a['client_wall_utc_us'], 1000000);
    expect(b['client_wall_utc_us'], 0);
    // Controller classifies the reversal; helper never substitutes a synthetic time.
  });
}
