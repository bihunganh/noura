import 'dart:async';
import 'dart:convert';
import 'dart:io';

const clockSynthetic = 'SYNTHETIC_CLOCK_CLIENT_CAPTURE_NOT_DEV';
const clockLive = 'LIVE_CLOCK_CLIENT_CAPTURE';

final class ClockCaptureFailure implements Exception {
  const ClockCaptureFailure();
  @override
  String toString() => 'CLOCK_CAPTURE_STOPPED_REDACTED';
}

void clockCheck(bool value) {
  if (!value) throw const ClockCaptureFailure();
}

void clockKeys(Map<String, dynamic> value, Set<String> keys) =>
    clockCheck(value.length == keys.length && value.keys.every(keys.contains));

/// State and native reads only. No network, server clock, credentials or settings.
final class ClockCaptureEngine {
  ClockCaptureEngine({
    required this.runId,
    required this.instanceId,
    required this.kind,
    required this.runtimeHash,
    required this.helperHash,
    required this.samples,
    required this.processId,
    required this.frequency,
    required this.wall,
    required this.ticks,
  }) {
    clockCheck(
      {clockSynthetic, clockLive}.contains(kind) &&
          processId > 0 &&
          frequency > 0 &&
          samples.length == 3,
    );
    for (var i = 0; i < 3; i++) {
      clockCheck(samples[i]['sample_id'] == 'CP0${i + 1}');
      clockCheck(
        RegExp(r'^[0-9a-f-]{36}$').hasMatch(samples[i]['sample_nonce']!),
      );
    }
  }
  final String runId, instanceId, kind, runtimeHash, helperHash;
  final List<Map<String, String>> samples;
  final int processId, frequency;
  final int Function() wall, ticks;
  int sequence = 0, sampleIndex = 0, lastTick = -1;
  bool pending = false, closed = false;

  Map<String, dynamic> get header => {
    'protocol': 'noura-clock-client-header-v1',
    'kind': kind,
    'run_id': runId,
    'instance_id': instanceId,
    'pid': processId,
    'frequency_hz': frequency,
    'runtime_sha256': runtimeHash,
    'helper_sha256': helperHash,
  };

  Map<String, dynamic> apply(Map<String, dynamic> command) {
    clockKeys(command, {
      'run_id',
      'seq',
      'command',
      'sample_id',
      'sample_nonce',
    });
    clockCheck(
      !closed &&
          sampleIndex < 3 &&
          command['run_id'] == runId &&
          command['seq'] is int &&
          command['seq'] == sequence + 1,
    );
    final expected = samples[sampleIndex];
    clockCheck(
      command['sample_id'] == expected['sample_id'] &&
          command['sample_nonce'] == expected['sample_nonce'] &&
          command['command'] == (pending ? 'AFTER' : 'BEFORE'),
    );
    final a = ticks(), time = wall(), b = ticks();
    clockCheck(a >= 0 && a >= lastTick && b >= a);
    final event = {
      ...header,
      'protocol': 'noura-clock-client-event-v1',
      'seq': ++sequence,
      'phase': pending ? 'AFTER' : 'BEFORE',
      'sample_id': expected['sample_id'],
      'sample_nonce': expected['sample_nonce'],
      'client_wall_utc_us': time,
      'm_a_ticks': a,
      'm_b_ticks': b,
    };
    lastTick = b;
    if (pending) sampleIndex++;
    pending = !pending;
    return event;
  }
}

Future<void> _writeExclusive(File file, Object value) async {
  await file.create(exclusive: true);
  final handle = await file.open(mode: FileMode.writeOnly);
  try {
    await handle.writeString('${jsonEncode(value)}\n');
    await handle.flush();
  } finally {
    await handle.close();
  }
}

/// Fixed-size stdin frames. Canonical encoding rejects duplicate/hidden keys.
Stream<String> _commands() async* {
  final bytes = <int>[];
  await for (final chunk in stdin) {
    for (final byte in chunk) {
      if (byte == 10) {
        // Windows text pipes use CRLF; accept that delimiter, not arbitrary trim.
        if (bytes.isNotEmpty && bytes.last == 13) bytes.removeLast();
        yield utf8.decode(bytes);
        bytes.clear();
      } else {
        clockCheck(bytes.length < 4096);
        bytes.add(byte);
      }
    }
  }
  clockCheck(bytes.isEmpty);
}

Future<void> main(List<String> args) async {
  Directory? directory;
  ClockCaptureEngine? engine;
  Timer? queryTimer, totalTimer;
  var stopped = false;
  Future<void> stop(String reason) async {
    if (stopped) return;
    stopped = true;
    engine?.closed = true;
    queryTimer?.cancel();
    totalTimer?.cancel();
    if (directory != null) {
      try {
        await _writeExclusive(File('${directory.path}/stopped.json'), {
          if (engine != null) ...engine.header,
          'protocol': 'noura-clock-client-stop-v1',
          'reason': reason,
        });
      } catch (_) {
        /* No raw paths/errors. */
      }
    }
    stdout.writeln(jsonEncode({'notice': 'STOPPED', 'reason': reason}));
    await stdout.flush();
    exit(2);
  }

  try {
    clockCheck(args.length == 2 && args[0] == '--config');
    final configFile = File(args[1]);
    clockCheck(await configFile.length() <= 16384);
    final config =
        jsonDecode(await configFile.readAsString()) as Map<String, dynamic>;
    clockKeys(config, {
      'run_id',
      'instance_id',
      'kind',
      'runtime_sha256',
      'helper_sha256',
      'runtime_path',
      'helper_path',
      'directory',
      'samples',
    });
    clockCheck(
      await File(Platform.resolvedExecutable).resolveSymbolicLinks() ==
              await File(
                config['runtime_path'] as String,
              ).resolveSymbolicLinks() &&
          await File(Platform.script.toFilePath()).resolveSymbolicLinks() ==
              await File(
                config['helper_path'] as String,
              ).resolveSymbolicLinks(),
    );
    directory = Directory(config['directory'] as String);
    clockCheck(await directory.exists());
    final watch = Stopwatch()..start();
    engine = ClockCaptureEngine(
      runId: config['run_id'] as String,
      instanceId: config['instance_id'] as String,
      kind: config['kind'] as String,
      runtimeHash: config['runtime_sha256'] as String,
      helperHash: config['helper_sha256'] as String,
      samples: (config['samples'] as List)
          .map((v) => (v as Map).cast<String, String>())
          .toList(),
      processId: pid,
      frequency: watch.frequency,
      wall: () => DateTime.now().toUtc().microsecondsSinceEpoch,
      ticks: () => watch.elapsedTicks,
    );
    await _writeExclusive(File('${directory.path}/header.json'), engine.header);
    stdout.writeln(jsonEncode({'notice': 'READY'}));
    await stdout.flush();
    totalTimer = Timer(const Duration(seconds: 120), () {
      unawaited(stop('CAPTURE_DEADLINE'));
    });
    await for (final line in _commands()) {
      clockCheck(!stopped);
      if (line == '{"command":"ABORT"}') {
        await stop('CONTROLLER_ABORT');
      }
      if (line == '{"command":"FINISH"}') {
        clockCheck(engine.sampleIndex == 3 && !engine.pending);
        engine.closed = true;
        stopped = true;
        totalTimer.cancel();
        queryTimer?.cancel();
        await _writeExclusive(File('${directory.path}/complete.json'), {
          ...engine.header,
          'protocol': 'noura-clock-client-complete-v1',
          'seq': engine.sequence,
        });
        stdout.writeln(jsonEncode({'notice': 'COMPLETE'}));
        await stdout.flush();
        return;
      }
      final command = jsonDecode(line) as Map<String, dynamic>;
      clockCheck(jsonEncode(command) == line);
      final event = engine.apply(command);
      if (event['phase'] == 'AFTER') queryTimer?.cancel();
      final name =
          '${event['sample_id']}.${(event['phase'] as String).toLowerCase()}.json';
      await _writeExclusive(File('${directory.path}/$name'), event);
      clockCheck(!stopped);
      if (event['phase'] == 'BEFORE') {
        queryTimer = Timer(const Duration(seconds: 10), () {
          unawaited(stop('QUERY_DEADLINE'));
        });
      }
      stdout.writeln(
        jsonEncode({'notice': 'ACK', 'file': name, 'seq': event['seq']}),
      );
      await stdout.flush();
    }
    await stop('INPUT_CLOSED');
  } catch (_) {
    await stop('PROTOCOL_OR_IO_FAILED');
  } finally {
    queryTimer?.cancel();
    totalTimer?.cancel();
  }
}
