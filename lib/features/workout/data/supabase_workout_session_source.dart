import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../application/workout_session_controller.dart';

enum WorkoutSdkSessionPhase { locked, ready, unavailable }

/// LOCAL lifecycle hint only. Parsing claims does NOT verify JWT signatures,
/// revocation, profile completion, permissions, or backend session existence.
final class _SessionSnapshot {
  const _SessionSnapshot(this.session, this.sessionId, this.expiresAt);
  final Session session;
  final String sessionId;
  final DateTime expiresAt;
  String get owner => session.user.id;
}

/// SDK v2 session source for future Workout adapters/composition. Does not sign
/// in/out, refresh tokens, query profiles, mutate SDK configuration or own client.
/// UI may observe phase/identity; adapters MUST capture/validate a lease before
/// dispatch and before publishing results. Cached identity alone is insufficient.
final class SupabaseWorkoutSessionSource extends ChangeNotifier {
  SupabaseWorkoutSessionSource(this._client, {DateTime Function()? clock})
    : _clock = clock ?? _now {
    _synchronize(notify: false);
    _subscription = _client.auth.onAuthStateChange.listen(
      _onEvent,
      onError: (Object _, StackTrace _) => _onFailure(),
      onDone: _onStreamClosed,
    );
  }

  static DateTime _now() => DateTime.now().toUtc();
  final SupabaseClient _client;
  final DateTime Function() _clock;
  final _random = Random.secure();
  StreamSubscription<AuthState>? _subscription;
  Timer? _expiryTimer;
  bool _closed = false,
      _faulted = false,
      _recovery = false,
      _streamClosed = false;
  String? _owner, _sessionId;
  String? _observedOwner, _observedSessionId;
  WorkoutIdentity? _identity;
  WorkoutSdkSessionPhase _phase = WorkoutSdkSessionPhase.locked;
  WorkoutIdentity? get identity => _identity;
  WorkoutSdkSessionPhase get phase => _phase;

  _SessionSnapshot? _snapshot() {
    final session = _client.auth.currentSession;
    if (session == null) return null;
    try {
      final token = session.accessToken;
      if (token.length > 16384) return null;
      final segments = token.split('.');
      if (segments.length != 3 || segments.any((s) => s.isEmpty)) return null;
      final claims = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(segments[1]))),
      );
      if (claims is! Map<String, dynamic>) return null;
      final sub = claims['sub'],
          sid = claims['session_id'],
          exp = claims['exp'];
      if (sub is! String ||
          sub != session.user.id ||
          sub.trim().isEmpty ||
          sub != sub.trim() ||
          sub.length > 160 ||
          sid is! String ||
          !RegExp(
            r'^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$',
          ).hasMatch(sid) ||
          exp is! int ||
          exp <= 0 ||
          exp > 253402300799 ||
          session.tokenType.toLowerCase() != 'bearer') {
        return null;
      }
      final expiry = DateTime.fromMillisecondsSinceEpoch(
        exp * 1000,
        isUtc: true,
      );
      if (!expiry.isAfter(_clock().toUtc())) return null;
      return _SessionSnapshot(session, sid, expiry);
    } catch (_) {
      // Never propagate a parser exception containing credential material.
      return null;
    }
  }

  void _clear(WorkoutSdkSessionPhase phase) {
    _expiryTimer?.cancel();
    _expiryTimer = null;
    _owner = null;
    _sessionId = null;
    _identity = null;
    _phase = phase;
  }

  void _synchronize({bool notify = true}) {
    if (_closed) return;
    final before = _identity, oldPhase = _phase;
    final candidate = !_faulted && !_recovery ? _snapshot() : null;
    // Initial/replacement sessions wait for a matching PUBLIC SDK event. A
    // currentSession snapshot alone could precede a queued recovery event.
    final snapshot =
        candidate != null &&
            candidate.owner == _observedOwner &&
            candidate.sessionId == _observedSessionId
        ? candidate
        : null;
    if (snapshot == null) {
      _clear(
        _faulted || _recovery || _client.auth.currentSession != null
            ? WorkoutSdkSessionPhase.unavailable
            : WorkoutSdkSessionPhase.locked,
      );
    } else {
      if (_identity == null ||
          snapshot.owner != _owner ||
          snapshot.sessionId != _sessionId) {
        // Opaque local scope key, NOT an access/refresh token or server authority.
        final key = base64Url
            .encode(List.generate(24, (_) => _random.nextInt(256)))
            .replaceAll('=', '');
        _identity = WorkoutIdentity(snapshot.owner, key);
        _owner = snapshot.owner;
        _sessionId = snapshot.sessionId;
      }
      _phase = WorkoutSdkSessionPhase.ready;
      _expiryTimer?.cancel();
      _expiryTimer = Timer(
        snapshot.expiresAt.difference(_clock().toUtc()),
        _synchronize,
      );
    }
    if (notify && (!identical(before, _identity) || oldPhase != _phase)) {
      notifyListeners();
    }
  }

  void _onEvent(AuthState event) {
    if (_closed) return;
    // Compare event credentials only in memory. Old queued/replayed events must
    // not replace the authoritative CURRENT SDK snapshot with an older session.
    if (event.event == AuthChangeEvent.signedOut) {
      final hadIdentity = _identity != null;
      final oldPhase = _phase;
      _clear(WorkoutSdkSessionPhase.locked);
      _faulted = false;
      _recovery = false;
      _observedOwner = null;
      _observedSessionId = null;
      if (hadIdentity || oldPhase != _phase) notifyListeners();
      _synchronize();
      return;
    }
    final current = _client.auth.currentSession;
    if (event.session?.accessToken != current?.accessToken ||
        event.session?.user.id != current?.user.id) {
      _synchronize();
      return;
    }
    _faulted = false;
    final snapshot = _snapshot();
    _observedOwner = snapshot?.owner;
    _observedSessionId = snapshot?.sessionId;
    if (event.event == AuthChangeEvent.passwordRecovery) {
      _recovery = true;
    } else if (event.event == AuthChangeEvent.signedIn ||
        event.event == AuthChangeEvent.initialSession) {
      _recovery = false;
    }
    _synchronize();
  }

  void _onFailure() {
    if (_closed) return;
    _faulted = true;
    _synchronize();
  }

  void _onStreamClosed() {
    _streamClosed = true;
    _onFailure();
  }

  /// Explicit recovery after a stream failure. Does not refresh/re-authenticate.
  /// A password-recovery session stays blocked until an appropriate SDK event.
  void recheck() {
    if (_closed || _streamClosed) return;
    _faulted = false;
    _synchronize();
  }

  WorkoutSessionLease capture(WorkoutIdentity identity) {
    _synchronize();
    if (_closed || !identical(identity, _identity)) {
      throw StateError('Workout authentication changed.');
    }
    final snapshot = _snapshot();
    if (snapshot == null) {
      throw StateError('Workout authentication unavailable.');
    }
    return WorkoutSessionLease._(
      this,
      identity,
      snapshot.session,
      snapshot.expiresAt,
    );
  }

  bool _matches(WorkoutIdentity identity, DateTime expiry) {
    _synchronize();
    return !_closed &&
        identical(_identity, identity) &&
        expiry.isAfter(_clock().toUtc());
  }

  @override
  void dispose() {
    _closed = true;
    _clear(WorkoutSdkSessionPhase.locked);
    unawaited(_subscription?.cancel());
    super.dispose();
  }
}

/// Request-scoped credential snapshot. Refresh does not exchange this token
/// under an in-flight command. Never persist/log/serialize a lease or its token.
final class WorkoutSessionLease {
  WorkoutSessionLease._(
    this._source,
    this.identity,
    this._session,
    this._expiresAt,
  );
  final SupabaseWorkoutSessionSource _source;
  final WorkoutIdentity identity;
  final Session _session;
  final DateTime _expiresAt;
  bool get isCurrent => _source._matches(identity, _expiresAt);
  String get accessToken {
    if (!isCurrent) throw StateError('Workout authentication changed.');
    return _session.accessToken;
  }
}
