import '../application/workout_calendar.dart';
import '../application/workout_session_controller.dart';
import '../domain/workout.dart';
import 'supabase_workout_host_context_loader.dart';
import 'supabase_workout_session_source.dart';
import 'supabase_workout_timezone_gateway.dart';
import 'workout_load_trace.dart';

final class _Witness {
  const _Witness(this.sample, this.lease, this.tick, this.wall);
  final WorkoutCalendarSample sample;
  final WorkoutSessionLease lease;
  final Duration tick;
  final DateTime wall;
}

/// Bounded server-calendar hints for synchronous client validation. No conversion
/// from device timezone/UTC offsets, no expired-cache fallback, no write authority.
/// Server execution must independently enforce date/zone/owner constraints.
final class WorkoutCalendarResolver {
  WorkoutCalendarResolver({
    required this.source,
    required this.gateway,
    DateTime Function()? clock,
    this.monotonicNow,
    this.trace = const WorkoutLoadTrace(),
  }) : _clock = clock ?? _utcNow {
    source.addListener(_invalidate);
  }
  static DateTime _utcNow() => DateTime.now().toUtc();
  final SupabaseWorkoutSessionSource source;
  final WorkoutCalendarGateway gateway;
  final WorkoutLoadTrace trace;
  final DateTime Function() _clock;
  final Duration Function()? monotonicNow;
  final Stopwatch _watch = Stopwatch()..start();
  Duration get _tick => monotonicNow?.call() ?? _watch.elapsed;
  final _entries = <String, _Witness>{};
  final _requests = <String, int>{};
  // A provider rebuild can start two initial reads for the same live session.
  // Share only the in-flight startup call. Picker refreshes remain independent.
  ({
    WorkoutSessionLease lease,
    WorkoutTimezoneGateway preferences,
    Future<WorkoutTimezoneBinding> result,
  })?
  _startup;
  int _epoch = 0, _serial = 0;
  bool _disposed = false;
  void _invalidate() {
    _epoch++;
    _startup = null;
    _entries.clear();
    _requests.clear();
  }

  Future<WorkoutDate> refresh(WorkoutSessionLease lease, String zone) async {
    if (_disposed || !lease.isCurrent) throw const WorkoutCalendarFailure();
    final epoch = _epoch, request = ++_serial;
    _requests[zone] = request;
    _entries.remove(zone);
    final tick = _tick, wall = _clock();
    try {
      final sample = await trace.run(
        WorkoutLoadStep.calendarRead,
        () => gateway.readCalendar(lease, zone),
      );
      if (_disposed ||
          _epoch != epoch ||
          _requests[zone] != request ||
          !lease.isCurrent ||
          !identical(sample.identity, lease.identity) ||
          sample.timezoneIana != zone ||
          !sample.issuedAt.isUtc ||
          !sample.validUntil.isUtc ||
          sample.validUntil.difference(sample.issuedAt) <= Duration.zero ||
          sample.validUntil.difference(sample.issuedAt) >
              const Duration(minutes: 5)) {
        throw const WorkoutCalendarFailure();
      }
      final entry = _Witness(sample, lease, tick, wall);
      _check(entry);
      _entries[zone] = entry;
      _requests.remove(zone);
      return sample.today;
    } catch (_) {
      // An older late failure must not evict a newer successful refresh.
      if (_requests[zone] == request) {
        _entries.remove(zone);
        _requests.remove(zone);
      }
      throw const WorkoutCalendarFailure();
    }
  }

  void _check(_Witness entry) {
    final now = _clock();
    final elapsed = _tick - entry.tick, wall = now.difference(entry.wall);
    final remaining = entry.sample.validUntil.difference(entry.sample.issuedAt);
    if ((elapsed - wall).abs() > const Duration(seconds: 2)) {
      trace.emit(
        WorkoutLoadStep.calendarWitness,
        WorkoutLoadOutcome.clockMismatch,
      );
    }
    if (_disposed ||
        !entry.lease.isCurrent ||
        !identical(source.identity, entry.sample.identity) ||
        !entry.wall.isUtc ||
        !now.isUtc ||
        elapsed < Duration.zero ||
        wall < Duration.zero ||
        (elapsed - wall).abs() > const Duration(seconds: 2) ||
        elapsed >= remaining ||
        wall >= remaining) {
      trace.emit(WorkoutLoadStep.calendarWitness, WorkoutLoadOutcome.rejected);
      throw const WorkoutCalendarFailure();
    }
    trace.emit(WorkoutLoadStep.calendarWitness, WorkoutLoadOutcome.passed);
  }

  WorkoutDate todayForTimezone(String zone) {
    final entry = _entries[zone];
    if (entry == null) throw const WorkoutCalendarFailure();
    _check(entry);
    return entry.sample.today;
  }

  Future<void> refreshForIdentity(WorkoutIdentity identity, String zone) async {
    await refresh(source.capture(identity), zone);
  }

  Future<WorkoutTimezoneBinding> initialBinding(
    WorkoutSessionLease lease,
    WorkoutTimezoneGateway preferences,
  ) async {
    if (_disposed ||
        !lease.isCurrent ||
        !identical(source.identity, lease.identity)) {
      throw const WorkoutCalendarFailure();
    }
    final pending = _startup;
    final epoch = _epoch;
    final join =
        pending != null &&
        identical(pending.preferences, preferences) &&
        identical(pending.lease.identity, lease.identity) &&
        pending.lease.isCurrent &&
        pending.lease.accessToken == lease.accessToken;
    final result = join ? pending.result : accountBinding(lease, preferences);
    if (!join) {
      _startup = (lease: lease, preferences: preferences, result: result);
    }
    try {
      final binding = await result;
      if (_disposed ||
          _epoch != epoch ||
          !lease.isCurrent ||
          !identical(binding.identity, lease.identity)) {
        throw const WorkoutCalendarFailure();
      }
      todayForTimezone(binding.timezoneIana);
      return binding;
    } finally {
      if (identical(_startup?.result, result)) _startup = null;
    }
  }

  Future<WorkoutTimezoneBinding> accountBinding(
    WorkoutSessionLease lease,
    WorkoutTimezoneGateway preferences,
  ) async {
    final binding = await preferences.readBinding(lease);
    if (_disposed ||
        !lease.isCurrent ||
        !identical(binding.identity, lease.identity)) {
      throw const WorkoutCalendarFailure();
    }
    await refresh(lease, binding.timezoneIana);
    return binding;
  }

  void dispose() {
    _disposed = true;
    source.removeListener(_invalidate);
    _invalidate();
    _watch.stop();
  }
}
