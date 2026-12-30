import 'package:noura/features/progress/application/progress_protocol.dart';

import 'progress_context_diagnostics.dart';

final class IssuedTimeFailure implements Exception {
  const IssuedTimeFailure();
  @override
  String toString() => 'Issued-time diagnostic stopped; preserve evidence.';
}

void issuedNeed(bool condition) {
  if (!condition) throw const IssuedTimeFailure();
}

/// RAM-only endpoints. The SDK receives the exact value read by [sdkClock].
/// This hook never offsets, clamps, retries or replaces that returned value.
final class IssuedTimeObservation {
  IssuedTimeObservation({DateTime Function()? clock}) : _clock = clock ?? _now;
  static DateTime _now() => DateTime.now().toUtc();
  static const signedLimit = 86400000000;
  static const durationLimit = 120000000;
  final DateTime Function() _clock;
  final _watch = Stopwatch()..start();
  DateTime? _dispatch, _observer, _sdk, _issued, _until;
  int? _dispatchMono, _observerMono, _sdkMono, _observerBracket, _sdkBracket;
  int _calls = 0;
  bool _started = false, _observed = false, _ended = false, _badHook = false;
  ContextCandidate candidate = ContextCandidate.notObserved;
  ContextSdkOutcome outcome = ContextSdkOutcome.rejected;
  ContextRunnerPolicy policy = ContextRunnerPolicy.notReached;
  bool scopeBefore = false, scopeAfter = false, disposeFailed = false;
  int? httpStatus;

  void dispatch() {
    issuedNeed(!_started && !_ended);
    _started = true;
    _dispatch = _clock().toUtc();
    _dispatchMono = _watch.elapsedMicroseconds;
    candidate = ContextCandidate.responseIncomplete;
  }

  void observe(Object? raw, {required String owner, required String nonce}) {
    issuedNeed(_started && !_observed && !_ended);
    _observed = true;
    final before = _watch.elapsedMicroseconds;
    _observer = _clock().toUtc();
    _observerMono = _watch.elapsedMicroseconds;
    _observerBracket = _observerMono! - before;
    candidate = classifyContextCandidate(
      raw,
      expectedOwner: owner,
      expectedNonce: nonce,
      receivedAtUtc: _observer!,
      elapsed: Duration(microseconds: _observerMono! - _dispatchMono!),
    );
    // These outcomes have passed the frozen classifier's binding/time decoder.
    if ({
      ContextCandidate.ttlNonPositive,
      ContextCandidate.ttlOverLimit,
      ContextCandidate.issuedAfterObserverClock,
      ContextCandidate.expiredAtObserverClock,
      ContextCandidate.monotonicBudgetExhausted,
      ContextCandidate.dateShape,
      ContextCandidate.configuredCandidate,
    }.contains(candidate)) {
      final c = progressWireMap(
        progressWireMap(progressWireMap(raw)['body'])['calendar'],
      );
      _issued = progressWireTime(c['issued_at']);
      _until = progressWireTime(c['valid_until']);
    }
  }

  DateTime sdkClock() {
    final before = _watch.elapsedMicroseconds;
    final value = _clock().toUtc();
    final after = _watch.elapsedMicroseconds;
    if (!_ended) {
      _calls++;
      if (!_observed || _sdk != null || !_started) _badHook = true;
      if (_calls == 1) {
        _sdk = value;
        _sdkMono = after;
        _sdkBracket = after - before;
      }
    }
    return value;
  }

  Map<String, Object?> finish() {
    issuedNeed(!_ended);
    _ended = true;
    final bound =
        !_badHook &&
        _calls == 1 &&
        _issued != null &&
        _until != null &&
        _observer != null &&
        _sdk != null &&
        _dispatch != null;
    final values = <String, int?>{
      'issued_minus_observer_us': bound
          ? _issued!.difference(_observer!).inMicroseconds
          : null,
      'issued_minus_sdk_us': bound
          ? _issued!.difference(_sdk!).inMicroseconds
          : null,
      'sdk_minus_observer_us': bound
          ? _sdk!.difference(_observer!).inMicroseconds
          : null,
      'ttl_us': bound ? _until!.difference(_issued!).inMicroseconds : null,
      'remaining_at_sdk_us': bound
          ? _until!.difference(_sdk!).inMicroseconds
          : null,
      'wall_dispatch_to_observer_us': bound
          ? _observer!.difference(_dispatch!).inMicroseconds
          : null,
      'wall_dispatch_to_sdk_us': bound
          ? _sdk!.difference(_dispatch!).inMicroseconds
          : null,
      'monotonic_dispatch_to_observer_us': bound
          ? _observerMono! - _dispatchMono!
          : null,
      'monotonic_dispatch_to_sdk_us': bound ? _sdkMono! - _dispatchMono! : null,
      'observer_clock_bracket_us': bound ? _observerBracket : null,
      'sdk_clock_bracket_us': bound ? _sdkBracket : null,
    };
    final rangeOk = values.entries.every(
      (e) =>
          e.value == null ||
          (e.key.startsWith('monotonic_') || e.key.endsWith('_bracket_us')
              ? e.value! >= 0 && e.value! <= durationLimit
              : e.value!.abs() <= signedLimit),
    );
    final inconsistent =
        bound &&
        outcome == ContextSdkOutcome.accepted &&
        values['issued_minus_sdk_us']! > 0;
    final quality = !rangeOk
        ? 'outOfRange'
        : inconsistent
        ? 'inconsistent'
        : bound
        ? 'available'
        : 'unavailable';
    if (!rangeOk || inconsistent) {
      for (final k in values.keys) {
        values[k] = null;
      }
    }
    final report = Map<String, Object?>.unmodifiable({
      'evidence_kind': 'SYNTHETIC_ISSUED_TIME_CONTEXT_V1',
      'request_id': 'ITQ03',
      'actor_alias': 'A',
      'candidate': candidate.name,
      'sdk_outcome': outcome.name,
      'runner_policy': policy.name,
      'http_status': httpStatus,
      'scope_before': scopeBefore,
      'scope_after': scopeAfter,
      'dispose_failed': disposeFailed,
      'hook_binding': bound
          ? 'bound'
          : _calls == 0
          ? 'absent'
          : 'unavailable',
      'quality': quality,
      'sdk_clock_call_count': _calls <= 16 ? _calls : null,
      'field_availability': values.entries
          .where((e) => e.value != null)
          .map((e) => e.key)
          .toList(growable: false),
      ...values,
    });
    // Clear retained references. This is not a secure RAM-zeroization claim.
    _dispatch = _observer = _sdk = _issued = _until = null;
    _watch.stop();
    return report;
  }
}
