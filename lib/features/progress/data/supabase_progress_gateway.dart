import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/m6_dev_build.dart';
import '../../../core/config/supabase_config.dart';
import '../../workout/application/workout_session_controller.dart'
    show WorkoutIdentity;
import '../../workout/data/supabase_workout_session_source.dart';
import '../application/progress_controller.dart';
import '../application/progress_protocol.dart';
import '../application/progress_pending.dart' show ProgressMutationGateway;
import '../domain/progress.dart';
import '../application/progress_runtime_policy.dart';

/// Optional observer of a validated read only. No transport credentials escape.
typedef ProgressReadDecoder =
    ProgressSnapshot Function(
      Object envelope,
      String expectedNonce,
      bool Function() leaseCurrent,
    );

/// Generic failure: never surface PostgREST errors, tokens or health values.
final class ProgressSdkFailure implements Exception {
  const ProgressSdkFailure();
  @override
  String toString() =>
      'Chưa xác định được kết quả tiến trình. Giữ yêu cầu để đối chiếu.';
}

String newProgressUuid() {
  final r = Random.secure(), b = List.generate(16, (_) => 0);
  for (var i = 0; i < b.length; i++) {
    b[i] = r.nextInt(256);
  }
  b[6] = (b[6] & 15) | 64;
  b[8] = (b[8] & 63) | 128;
  final s = b.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
  return '${s.substring(0, 8)}-${s.substring(8, 12)}-${s.substring(12, 16)}-${s.substring(16, 20)}-${s.substring(20)}';
}

/// Reuses the already tested SDK-v2 auth lease mechanism without changing M2.
/// Owns only its wrapper/source, never signs in/out, refreshes or owns the client.
/// Local JWT parsing is a lifecycle hint, never signature/profile authorization.
final class SupabaseProgressSessionSource extends ChangeNotifier {
  SupabaseProgressSessionSource(
    SupabaseClient client, {
    DateTime Function()? clock,
  }) : _sdk = SupabaseWorkoutSessionSource(client, clock: clock),
       _clock = clock ?? _now {
    _sdk.addListener(_changed);
    _changed();
  }
  final SupabaseWorkoutSessionSource _sdk;
  static DateTime _now() => DateTime.now().toUtc();
  final DateTime Function() _clock;
  final _leases = Expando<({Stopwatch age, Duration budget})>();
  WorkoutIdentity? _identity;
  ProgressSessionScope? _scope;
  bool _disposed = false;
  void _changed() {
    final identity = _sdk.identity;
    if (identical(identity, _identity)) return;
    _identity = identity;
    _scope = identity == null
        ? null
        : ProgressSessionScope(
            ownerId: identity.ownerId,
            isCurrent: () => _matches(identity),
          );
    notifyListeners();
  }

  bool _matches(WorkoutIdentity id) {
    if (_disposed || !identical(_identity, id)) return false;
    try {
      return _sdk.capture(id).isCurrent;
    } catch (_) {
      return false;
    }
  }

  ProgressSessionScope? get scope {
    final s = _scope;
    return s != null && s.isCurrent() ? s : null;
  }

  WorkoutSessionLease _capture(ProgressSessionScope s) {
    if (_disposed || !identical(s, _scope) || !s.isCurrent()) {
      throw const ProgressSdkFailure();
    }
    final lease = _sdk.capture(_identity!);
    final claims = progressWireMap(
      jsonDecode(
        utf8.decode(
          base64Url.decode(
            base64Url.normalize(lease.accessToken.split('.')[1]),
          ),
        ),
      ),
    );
    final exp = claims['exp'];
    if (exp is! int) throw const ProgressSdkFailure();
    final remaining = DateTime.fromMillisecondsSinceEpoch(
      exp * 1000,
      isUtc: true,
    ).difference(_clock().toUtc());
    if (remaining <= Duration.zero) throw const ProgressSdkFailure();
    _leases[lease] = (age: Stopwatch()..start(), budget: remaining);
    return lease;
  }

  bool _leaseCurrent(WorkoutSessionLease lease) {
    final budget = _leases[lease];
    return !_disposed &&
        budget != null &&
        budget.age.elapsed < budget.budget &&
        lease.isCurrent;
  }

  void recheck() => _sdk.recheck();
  @override
  void dispose() {
    _disposed = true;
    _scope = null;
    _identity = null;
    _sdk.removeListener(_changed);
    _sdk.dispose();
    super.dispose();
  }
}

final class _PreviewBinding {
  _PreviewBinding(
    this.scope,
    this.lease,
    this.watch,
    this.deadline,
    this.receivedAt,
  );
  final ProgressSessionScope scope;
  final WorkoutSessionLease lease;
  final Stopwatch watch;
  final Duration deadline;
  final DateTime receivedAt;
  bool invalid = false;
}

/// Production preview/execute require the origin-bound candidate policy.
/// Default policy stays closed. No automatic retry, refresh, cache or fallback.
final class SupabaseProgressGateway
    implements ProgressReadGateway, ProgressMutationGateway {
  SupabaseProgressGateway({
    this.policy = const ProgressRuntimePolicy.closed(),
    required SupabaseConfig config,
    required this.source,
    this.timeout = const Duration(seconds: 15),
    DateTime Function()? clock,
  }) : backend = _endpoint(config, false),
       _key = config.normalizedPublishableKey,
       _clock = clock ?? _now,
       _waitForIssue =
           policy.waitsForIssuedTime ||
           (m6DevBuild &&
               !kIsWeb &&
               defaultTargetPlatform == TargetPlatform.android &&
               config.normalizedUrl == progressMediaOrigin &&
               const bool.fromEnvironment('NOURA_REVIEW_FULL_READ_V1') &&
               const bool.fromEnvironment('NOURA_M5_WAIT_FOR_ISSUE')),
       _issueWait = _naturalWait,
       _testMutations = false;

  @visibleForTesting
  SupabaseProgressGateway.forTesting({
    required SupabaseConfig config,
    required this.source,
    this.timeout = const Duration(seconds: 15),
    DateTime Function()? clock,
    bool allowLoopbackMutations = false,
    bool waitForIssuedTime = false,
    Future<void> Function(Duration)? issueWait,
  }) : policy = const ProgressRuntimePolicy.closed(),
       backend = _endpoint(config, true),
       _key = config.normalizedPublishableKey,
       _clock = clock ?? _now,
       _waitForIssue = waitForIssuedTime,
       _issueWait = issueWait ?? _naturalWait,
       _testMutations = allowLoopbackMutations {
    if (allowLoopbackMutations &&
        !{'127.0.0.1', '::1'}.contains(Uri.parse(backend).host)) {
      throw const ProgressSdkFailure();
    }
    if ((waitForIssuedTime || issueWait != null) &&
        (Uri.parse(backend).scheme != 'http' ||
            !{'127.0.0.1', '::1'}.contains(Uri.parse(backend).host))) {
      throw const ProgressSdkFailure();
    }
  }
  static DateTime _now() => DateTime.now().toUtc();
  static Future<void> _naturalWait(Duration duration) =>
      Future<void>.delayed(duration);
  // The integrated DEV host can wait once on the same verified response.
  // This never changes permissions, server timestamps or the expiry check.
  @visibleForTesting
  bool get naturalWaitEnabled => _waitForIssue;

  static const maxNaturalIssueWait = Duration(seconds: 2);
  @override
  final String backend;
  final String _key;
  final SupabaseProgressSessionSource source;
  final Duration timeout;
  final DateTime Function() _clock;
  final bool _waitForIssue;
  final Future<void> Function(Duration) _issueWait;
  final ProgressRuntimePolicy policy;
  final bool _testMutations;
  final _previews = Expando<_PreviewBinding>();
  bool _disposed = false;
  void dispose() => _disposed = true;
  static String _endpoint(SupabaseConfig c, bool testing) {
    final u = Uri.tryParse(c.normalizedUrl);
    if (u == null ||
        u.host.isEmpty ||
        u.userInfo.isNotEmpty ||
        u.hasQuery ||
        u.hasFragment ||
        (u.path.isNotEmpty && u.path != '/') ||
        !(u.scheme == 'https' ||
            (testing &&
                u.scheme == 'http' &&
                {'127.0.0.1', '::1'}.contains(u.host))) ||
        !SupabaseConfig(
          url: 'https://validation.invalid',
          publishableKey: c.normalizedPublishableKey,
        ).isValid) {
      throw const ProgressSdkFailure();
    }
    return u.replace(path: '').toString().replaceFirst(RegExp(r'/$'), '');
  }

  void _check(ProgressSessionScope s, WorkoutSessionLease lease) {
    if (_disposed ||
        !s.isCurrent() ||
        !policy.allowsReadOwner(s.ownerId) ||
        !source._leaseCurrent(lease)) {
      throw const ProgressSdkFailure();
    }
  }

  void _writeGate(ProgressSessionScope scope, ProgressCommand command) {
    if (!policy.allowsCommand(command.operation, command.data)) {
      throw const ProgressSdkFailure();
    }
    if ((!policy.allowsWritesTo(backend) ||
            !policy.allowsMutationOwner(scope.ownerId)) &&
        !_testMutations) {
      throw const ProgressSdkFailure();
    }
  }

  Future<Map<String, dynamic>> _rpc(
    ProgressSessionScope scope,
    WorkoutSessionLease lease,
    String action,
    Map<String, dynamic> params, {
    ProgressCommand? command,
    void Function(Object, String)? verifiedRead,
  }) async {
    PostgrestClient? rest;
    final candidateHttp = policy.newHttpClient();
    try {
      _check(scope, lease);
      final nonce = newProgressUuid();
      const names = {
        'context': 'read_progress_context',
        'read': 'read_progress_snapshot',
        'preview': 'preview_progress_mutation',
        'execute': 'execute_progress_mutation',
        'lookup': 'lookup_progress_receipt',
      };
      rest = PostgrestClient(
        '$backend/rest/v1',
        httpClient: candidateHttp,
        headers: {
          'apikey': _key,
          'Authorization': 'Bearer ${lease.accessToken}',
        },
        requestTimeout: timeout,
        retryEnabled: false,
      );
      final raw = await rest.rpc(
        names[action]!,
        params: {...params, 'p_request_nonce': nonce},
      );
      _check(scope, lease);
      if (utf8.encode(jsonEncode(raw)).length > 4259840) progressWireInvalid();
      final j = progressWireMap(raw);
      progressWireKeys(j, [
        'protocol',
        'action',
        'owner_id',
        'request_nonce',
        'body',
        if (command != null) ...['command_key', 'canonical_envelope'],
      ]);
      if (j['protocol'] != 'noura-progress-api-v1' ||
          j['action'] != action ||
          j['owner_id'] != scope.ownerId ||
          j['request_nonce'] != nonce ||
          (command != null &&
              (j['command_key'] != command.key ||
                  j['canonical_envelope'] != command.canonicalEnvelope))) {
        progressWireInvalid();
      }
      final body = progressWireMap(j['body']);
      if (action == 'read') verifiedRead?.call(j, nonce);
      return body;
    } catch (_) {
      throw const ProgressSdkFailure();
    } finally {
      candidateHttp?.close();
      try {
        await rest?.dispose();
      } catch (_) {
        throw const ProgressSdkFailure();
      }
      _check(scope, lease);
    }
  }

  Future<DateTime> _nowAtOrAfterIssue(
    DateTime issued,
    ProgressSessionScope scope,
    WorkoutSessionLease lease,
  ) async {
    var now = _clock().toUtc();
    if (_waitForIssue && now.isBefore(issued)) {
      final wait = issued.difference(now);
      if (wait > maxNaturalIssueWait) progressWireInvalid();
      await _issueWait(wait);
      // No clock offset, tolerance or TTL extension. The original strict
      // predicate below still has to hold after actual elapsed waiting.
      _check(scope, lease);
      now = _clock().toUtc();
    }
    return now;
  }

  Future<ProgressCalendar?> _context(
    Object? value,
    ProgressSessionScope scope,
    Stopwatch watch,
    WorkoutSessionLease lease,
  ) async {
    final j = progressWireMap(value);
    progressWireKeys(j, ['timezone', 'preference_version', 'calendar']);
    final version = progressWireVersion(j['preference_version'], zero: true);
    if (version == 0) {
      if (j['timezone'] != null || j['calendar'] != null) progressWireInvalid();
      return null;
    }
    final zone = progressWireText(j['timezone']);
    progressTimezoneShape(zone);
    final c = progressWireMap(j['calendar']);
    progressWireKeys(c, ['today', 'issued_at', 'valid_until']);
    final issued = progressWireTime(c['issued_at']),
        until = progressWireTime(c['valid_until']),
        now = await _nowAtOrAfterIssue(issued, scope, lease);
    final ttl = until.difference(issued),
        remaining = until.difference(now),
        budget = ttl - watch.elapsed;
    if (ttl <= Duration.zero ||
        ttl > const Duration(minutes: 5) ||
        now.isBefore(issued) ||
        remaining <= Duration.zero ||
        budget <= Duration.zero) {
      progressWireInvalid();
    }
    return ProgressCalendar(
      scope: scope,
      today: ProgressDate.parse(progressWireText(c['today'])),
      timezone: zone,
      preferenceVersion: version,
      observedAtUtc: now,
      expiresAtUtc: now.add(remaining < budget ? remaining : budget),
    );
  }

  Future<ProgressCalendar?> context(ProgressSessionScope scope) async {
    try {
      final lease = source._capture(scope), watch = Stopwatch()..start();
      final body = await _rpc(scope, lease, 'context', {});
      final c = await _context(body, scope, watch, lease);
      _check(scope, lease);
      return c;
    } catch (_) {
      throw const ProgressSdkFailure();
    }
  }

  @override
  Future<ProgressReadResult> read(
    ProgressSessionScope scope,
    ProgressRange range,
  ) => readWithDecoder(scope, range, null);

  Future<ProgressReadResult> readWithDecoder(
    ProgressSessionScope scope,
    ProgressRange range,
    ProgressReadDecoder? decoder,
  ) async {
    try {
      final lease = source._capture(scope), watch = Stopwatch()..start();
      late Object envelope;
      late String expectedNonce;
      final body = await _rpc(
        scope,
        lease,
        'read',
        {'p_from': range.start.value, 'p_to': range.end.value},
        verifiedRead: (response, nonce) {
          envelope = response;
          expectedNonce = nonce;
        },
      );
      progressWireKeys(body, ['snapshot', 'context']);
      final snapshot = decoder == null
              ? decodeProgressSnapshot(body['snapshot'], scope.ownerId, range)
              : decoder(envelope, expectedNonce, () {
                  _check(scope, lease);
                  return true;
                }),
          calendar = await _context(body['context'], scope, watch, lease);
      _check(scope, lease);
      return ProgressReadResult(
        scope: scope,
        snapshot: snapshot,
        calendar: calendar,
      );
    } catch (_) {
      throw const ProgressSdkFailure();
    }
  }

  Map<String, dynamic> _params(ProgressCommand c) => {
    'p_command_key': c.key,
    'p_canonical_envelope': c.canonicalEnvelope,
  };
  ProgressMutationResult _result(
    Map<String, dynamic> b,
    String action,
    ProgressSessionScope scope,
    ProgressCommand c,
  ) {
    switch (b['outcome']) {
      case 'applied':
        progressWireKeys(b, ['outcome', 'replayed', 'saved']);
        final replayed = progressWireBool(b['replayed']);
        if (action != 'execute' && !replayed) progressWireInvalid();
        return ProgressMutationResult(
          ProgressOutcome.applied,
          replayed: replayed,
          saved: decodeProgressTarget(b['saved'], scope.ownerId, c),
        );
      case 'rejected':
        progressWireKeys(b, ['outcome', 'known_not_applied', 'stale']);
        if (b['known_not_applied'] != true) progressWireInvalid();
        return ProgressMutationResult(
          ProgressOutcome.rejected,
          stale: progressWireBool(b['stale']),
        );
      case 'unknown':
      case 'not_found':
        progressWireKeys(b, ['outcome', 'known_not_applied']);
        if (b['known_not_applied'] != false ||
            (b['outcome'] == 'not_found' && action != 'lookup')) {
          progressWireInvalid();
        }
        return ProgressMutationResult(
          b['outcome'] == 'unknown'
              ? ProgressOutcome.unknown
              : ProgressOutcome.notFound,
        );
      default:
        progressWireInvalid();
    }
  }

  @override
  Future<ProgressReply> preview(
    ProgressSessionScope scope,
    ProgressCommand command,
  ) async {
    try {
      _writeGate(scope, command);
      final lease = source._capture(scope), watch = Stopwatch()..start();
      final body = await _rpc(
        scope,
        lease,
        'preview',
        _params(command),
        command: command,
      );
      if (body['outcome'] != 'preview') {
        return _result(body, 'preview', scope, command);
      }
      progressWireKeys(body, [
        'outcome',
        'target',
        'warnings',
        'confirmation',
        'issued_at',
        'expires_at',
      ]);
      final proof = progressWireMap(body['confirmation']);
      progressWireKeys(proof, ['preview_id', 'secret']);
      final preview = ProgressServerPreview(
        command: command,
        ownerId: scope.ownerId,
        target: progressWireMap(body['target']),
        warnings: progressWireList(
          body['warnings'],
          2,
        ).map(progressWireText).toList(),
        previewId: progressWireUuid(proof['preview_id']),
        secret: progressWireUuid(proof['secret']),
        issuedAt: progressWireTime(body['issued_at']),
        expiresAt: progressWireTime(body['expires_at']),
      );
      final now = await _nowAtOrAfterIssue(preview.issuedAt, scope, lease),
          remaining = preview.expiresAt.difference(_clock().toUtc());
      final budget =
          preview.expiresAt.difference(preview.issuedAt) - watch.elapsed;
      if (now.isBefore(preview.issuedAt) ||
          remaining <= Duration.zero ||
          budget <= Duration.zero) {
        progressWireInvalid();
      }
      _previews[preview] = _PreviewBinding(
        scope,
        lease,
        watch,
        watch.elapsed + (remaining < budget ? remaining : budget),
        now,
      );
      _check(scope, lease);
      return preview;
    } catch (_) {
      throw const ProgressSdkFailure();
    }
  }

  @override
  void validatePreview(
    ProgressSessionScope scope,
    ProgressCommand command,
    ProgressServerPreview preview,
  ) {
    try {
      _executionBinding(scope, command, preview);
    } catch (_) {
      throw const ProgressSdkFailure();
    }
  }

  _PreviewBinding _executionBinding(
    ProgressSessionScope scope,
    ProgressCommand command,
    ProgressServerPreview preview,
  ) {
    _writeGate(scope, command);
    final binding = _previews[preview], now = _clock().toUtc();
    if (binding == null ||
        binding.invalid ||
        !identical(binding.scope, scope) ||
        preview.command.key != command.key ||
        preview.command.canonicalEnvelope != command.canonicalEnvelope) {
      throw const ProgressSdkFailure();
    }
    if (!source._leaseCurrent(binding.lease) ||
        binding.watch.elapsed >= binding.deadline ||
        now.isBefore(binding.receivedAt) ||
        !now.isBefore(preview.expiresAt)) {
      binding.invalid = true;
      throw const ProgressSdkFailure();
    }
    _check(scope, binding.lease);
    return binding;
  }

  @override
  Future<ProgressMutationResult> execute(
    ProgressSessionScope scope,
    ProgressCommand command,
    ProgressServerPreview preview,
  ) async {
    try {
      final binding = _executionBinding(scope, command, preview);
      final result = _result(
        await _rpc(scope, binding.lease, 'execute', {
          ..._params(command),
          'p_confirmation': preview.confirmationForTransport(),
        }, command: command),
        'execute',
        scope,
        command,
      );
      if (result.saved != null &&
          progressCanonicalJson(result.saved) !=
              progressCanonicalJson(preview.target)) {
        progressWireInvalid();
      }
      return result;
    } catch (_) {
      throw const ProgressSdkFailure();
    }
  }

  @override
  Future<ProgressMutationResult> lookup(
    ProgressSessionScope scope,
    ProgressCommand command,
  ) async {
    try {
      if (policy.assistantWeightOnly) _writeGate(scope, command);
      final lease = source._capture(scope);
      return _result(
        await _rpc(scope, lease, 'lookup', _params(command), command: command),
        'lookup',
        scope,
        command,
      );
    } catch (_) {
      throw const ProgressSdkFailure();
    }
  }
}
