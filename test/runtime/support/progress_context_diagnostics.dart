import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_protocol.dart';
import 'package:noura/features/progress/data/supabase_progress_gateway.dart';
import 'package:noura/features/progress/domain/progress.dart';

/// Observations only. No candidate is authorization or a backend success verdict.
enum ContextCandidate {
  notObserved,
  httpNon200,
  responseIncomplete,
  observerLimit,
  invalidJson,
  envelopeShape,
  envelopeFields,
  protocolMismatch,
  actionMismatch,
  ownerMismatch,
  nonceMismatch,
  contextShape,
  contextFields,
  preferenceVersion,
  unconfigured,
  unconfiguredFields,
  timezoneShape,
  calendarShape,
  calendarFields,
  timestampShape,
  ttlNonPositive,
  ttlOverLimit,
  issuedAfterObserverClock,
  expiredAtObserverClock,
  monotonicBudgetExhausted,
  dateShape,
  configuredCandidate,
  observerUnavailable,
}

enum ContextSdkOutcome { accepted, nullCalendar, rejected }

enum ContextRunnerPolicy {
  notReached,
  missingCalendar,
  utcVersionMismatch,
  expiredAtRunnerClock,
  candidate,
}

final class ContextDiagnosticReport {
  const ContextDiagnosticReport({
    required this.candidate,
    required this.sdkOutcome,
    required this.runnerPolicy,
    required this.scopeBefore,
    required this.scopeAfter,
    required this.disposeFailed,
    required this.routeBlocked,
    this.httpStatus,
  });
  final ContextCandidate candidate;
  final ContextSdkOutcome sdkOutcome;
  final ContextRunnerPolicy runnerPolicy;
  final bool scopeBefore, scopeAfter, disposeFailed, routeBlocked;
  final int? httpStatus;
  Map<String, Object?> toJson() => {
    'version': 'noura-context-diagnostics-v1',
    'evidence_kind': 'SYNTHETIC_LOOPBACK_CONTEXT_DIAGNOSTIC_NOT_LIVE',
    'candidate': candidate.name,
    'sdk_outcome': sdkOutcome.name,
    'runner_policy': runnerPolicy.name,
    'scope_before': scopeBefore,
    'scope_after': scopeAfter,
    'dispose_failed': disposeFailed,
    'route_blocked': routeBlocked,
    'http_status': httpStatus,
  };
  @override
  String toString() => jsonEncode(toJson());
}

/// Pure RAM-only classifier. Raw map, IDs, times and errors never enter output.
/// Ordering mirrors the frozen SDK validation; observer timing may differ from
/// SDK timing, so configuredCandidate never means that the SDK must accept.
ContextCandidate classifyContextCandidate(
  Object? raw, {
  required String expectedOwner,
  required String expectedNonce,
  required DateTime receivedAtUtc,
  required Duration elapsed,
}) {
  try {
    if (raw is! Map<String, dynamic>) return ContextCandidate.envelopeShape;
    try {
      progressWireKeys(raw, [
        'protocol',
        'action',
        'owner_id',
        'request_nonce',
        'body',
      ]);
    } catch (_) {
      return ContextCandidate.envelopeFields;
    }
    if (raw['protocol'] != 'noura-progress-api-v1') {
      return ContextCandidate.protocolMismatch;
    }
    if (raw['action'] != 'context') return ContextCandidate.actionMismatch;
    if (raw['owner_id'] != expectedOwner) return ContextCandidate.ownerMismatch;
    if (raw['request_nonce'] != expectedNonce) {
      return ContextCandidate.nonceMismatch;
    }
    final body = raw['body'];
    if (body is! Map<String, dynamic>) return ContextCandidate.contextShape;
    try {
      progressWireKeys(body, ['timezone', 'preference_version', 'calendar']);
    } catch (_) {
      return ContextCandidate.contextFields;
    }
    final int version;
    try {
      version = progressWireVersion(body['preference_version'], zero: true);
    } catch (_) {
      return ContextCandidate.preferenceVersion;
    }
    if (version == 0) {
      return body['timezone'] == null && body['calendar'] == null
          ? ContextCandidate.unconfigured
          : ContextCandidate.unconfiguredFields;
    }
    try {
      progressTimezoneShape(progressWireText(body['timezone']));
    } catch (_) {
      return ContextCandidate.timezoneShape;
    }
    final calendar = body['calendar'];
    if (calendar is! Map<String, dynamic>) {
      return ContextCandidate.calendarShape;
    }
    try {
      progressWireKeys(calendar, ['today', 'issued_at', 'valid_until']);
    } catch (_) {
      return ContextCandidate.calendarFields;
    }
    final DateTime issued, until;
    try {
      issued = progressWireTime(calendar['issued_at']);
      until = progressWireTime(calendar['valid_until']);
    } catch (_) {
      return ContextCandidate.timestampShape;
    }
    if (!receivedAtUtc.isUtc || elapsed.isNegative) {
      return ContextCandidate.observerUnavailable;
    }
    final ttl = until.difference(issued);
    if (ttl <= Duration.zero) return ContextCandidate.ttlNonPositive;
    if (ttl > const Duration(minutes: 5)) return ContextCandidate.ttlOverLimit;
    if (receivedAtUtc.isBefore(issued)) {
      return ContextCandidate.issuedAfterObserverClock;
    }
    if (until.difference(receivedAtUtc) <= Duration.zero) {
      return ContextCandidate.expiredAtObserverClock;
    }
    if (ttl - elapsed <= Duration.zero) {
      return ContextCandidate.monotonicBudgetExhausted;
    }
    try {
      ProgressDate.parse(progressWireText(calendar['today']));
    } catch (_) {
      return ContextCandidate.dateShape;
    }
    return ContextCandidate.configuredCandidate;
  } catch (_) {
    return ContextCandidate.observerUnavailable;
  }
}

final class _ProbeFailure implements Exception {
  const _ProbeFailure();
  @override
  String toString() => 'Offline context observer stopped.';
}

/// Only literal loopback, only a genuine gateway.context call, no live factory.
/// The frame tap is independent of the frozen gateway; source pins stay intact.
final class OfflineContextProbe {
  OfflineContextProbe({
    required Uri origin,
    DateTime Function()? clock,
    DateTime Function()? runnerClock,
    this.maximumResponseBytes = 4259840,
    this.simulateDisposeFailure = false,
  }) : origin = origin.replace(path: ''),
       clock = clock ?? _now,
       runnerClock = runnerClock ?? _now {
    if (origin.scheme != 'http' ||
        !{'127.0.0.1', '::1'}.contains(origin.host) ||
        origin.userInfo.isNotEmpty ||
        origin.hasQuery ||
        origin.hasFragment ||
        (origin.path.isNotEmpty && origin.path != '/') ||
        maximumResponseBytes < 1 ||
        maximumResponseBytes > 4259840) {
      throw const _ProbeFailure();
    }
  }
  static DateTime _now() => DateTime.now().toUtc();
  final Uri origin;
  final DateTime Function() clock;
  final DateTime Function() runnerClock;
  final int maximumResponseBytes;
  final bool simulateDisposeFailure;
  bool _used = false;

  Future<ContextDiagnosticReport> run(
    SupabaseProgressGateway gateway,
    ProgressSessionScope scope,
  ) async {
    if (_used || gateway.backend != origin.toString()) {
      throw const _ProbeFailure();
    }
    _used = true;
    bool current() {
      try {
        return scope.isCurrent();
      } catch (_) {
        return false;
      }
    }

    final before = current();
    final tap = _Tap(this, scope.ownerId);
    var outcome = ContextSdkOutcome.rejected,
        policy = ContextRunnerPolicy.notReached;
    return HttpOverrides.runWithHttpOverrides(() async {
      try {
        final calendar = await gateway.context(scope);
        if (calendar == null) {
          outcome = ContextSdkOutcome.nullCalendar;
          policy = ContextRunnerPolicy.missingCalendar;
        } else {
          outcome = ContextSdkOutcome.accepted;
          if (calendar.timezone != 'UTC' || calendar.preferenceVersion != 1) {
            policy = ContextRunnerPolicy.utcVersionMismatch;
          } else {
            policy = calendar.expiresAtUtc.isAfter(runnerClock().toUtc())
                ? ContextRunnerPolicy.candidate
                : ContextRunnerPolicy.expiredAtRunnerClock;
          }
        }
      } catch (_) {
        /* No exception type/message/stack payload is serialized. */
      } finally {
        tap.end();
      }
      return ContextDiagnosticReport(
        candidate: tap.candidate,
        sdkOutcome: outcome,
        runnerPolicy: policy,
        scopeBefore: before,
        scopeAfter: current(),
        disposeFailed: tap.disposeFailed,
        routeBlocked: tap.routeBlocked,
        httpStatus: tap.status,
      );
    }, _ProbeOverrides(tap));
  }
}

final class _Tap {
  _Tap(this.probe, this.owner);
  final OfflineContextProbe probe;
  String? owner, nonce;
  final clients = <HttpClient>[];
  final buffer = <int>[];
  final watch = Stopwatch();
  ContextCandidate candidate = ContextCandidate.notObserved;
  bool disposeFailed = false,
      routeBlocked = false,
      ended = false,
      overflow = false,
      dispatched = false;
  int? status;
  void route(String method, Uri uri) {
    final origin = probe.origin;
    if (dispatched ||
        method != 'POST' ||
        uri.scheme != origin.scheme ||
        uri.host != origin.host ||
        uri.port != origin.port ||
        uri.path != '/rest/v1/rpc/read_progress_context' ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.userInfo.isNotEmpty) {
      routeBlocked = true;
      throw const _ProbeFailure();
    }
    dispatched = true;
    watch.start();
  }

  void request(List<int> bytes) {
    final j = progressWireMap(progressDecodeJson(utf8.decode(bytes)));
    progressWireKeys(j, ['p_request_nonce']);
    nonce = progressWireUuid(j['p_request_nonce']);
  }

  void data(List<int> bytes) {
    if (ended || overflow || status != 200) return;
    if (buffer.length + bytes.length > probe.maximumResponseBytes) {
      overflow = true;
      buffer.clear();
      candidate = ContextCandidate.observerLimit;
      return;
    }
    buffer.addAll(bytes);
  }

  void done() {
    if (ended) return;
    if (status != 200) {
      candidate = ContextCandidate.httpNon200;
      buffer.clear();
      return;
    }
    if (overflow) return;
    try {
      final raw = jsonDecode(utf8.decode(buffer));
      candidate = classifyContextCandidate(
        raw,
        expectedOwner: owner!,
        expectedNonce: nonce!,
        receivedAtUtc: probe.clock().toUtc(),
        elapsed: watch.elapsed,
      );
    } catch (_) {
      candidate = ContextCandidate.invalidJson;
    } finally {
      buffer.clear();
    }
  }

  void error() {
    if (!ended) {
      candidate = ContextCandidate.responseIncomplete;
      buffer.clear();
    }
  }

  void end() {
    ended = true;
    buffer.clear();
    owner = null;
    nonce = null;
    for (final client in clients) {
      try {
        client.close(force: true);
      } catch (_) {
        /* No raw error. */
      }
    }
    clients.clear();
  }
}

final class _ProbeOverrides extends HttpOverrides {
  _ProbeOverrides(this.tap);
  final _Tap tap;
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final inner = super.createHttpClient(context)
      ..connectionTimeout = const Duration(seconds: 15)
      ..findProxy = (_) => 'DIRECT';
    tap.clients.add(inner);
    return _ProbeClient(inner, tap);
  }
}

final class _ProbeClient implements HttpClient {
  _ProbeClient(this.inner, this.tap);
  final HttpClient inner;
  final _Tap tap;
  @override
  Future<HttpClientRequest> openUrl(String method, Uri uri) async {
    tap.route(method, uri);
    return _ProbeRequest(await inner.openUrl(method, uri), tap);
  }

  @override
  Future<HttpClientRequest> postUrl(Uri uri) => openUrl('POST', uri);
  @override
  Future<HttpClientRequest> getUrl(Uri uri) => openUrl('GET', uri);
  @override
  void close({bool force = false}) {
    try {
      inner.close(force: force);
      if (tap.probe.simulateDisposeFailure && !tap.ended) {
        throw const _ProbeFailure();
      }
    } catch (_) {
      if (!tap.ended) {
        tap.disposeFailed = true;
      }
      rethrow;
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw const _ProbeFailure();
}

final class _ProbeRequest implements HttpClientRequest {
  _ProbeRequest(this.inner, this.tap) {
    inner.followRedirects = false;
    inner.maxRedirects = 0;
    inner.persistentConnection = false;
  }
  final HttpClientRequest inner;
  final _Tap tap;
  final bytes = <int>[];
  bool sent = false;
  @override
  HttpHeaders get headers => inner.headers;
  @override
  bool get followRedirects => false;
  @override
  set followRedirects(bool v) => inner.followRedirects = false;
  @override
  int get maxRedirects => 0;
  @override
  set maxRedirects(int v) => inner.maxRedirects = 0;
  @override
  bool get persistentConnection => false;
  @override
  set persistentConnection(bool v) => inner.persistentConnection = false;
  @override
  int get contentLength => inner.contentLength;
  @override
  set contentLength(int v) => inner.contentLength = v;
  @override
  Encoding get encoding => utf8;
  @override
  set encoding(Encoding v) {
    if (v != utf8) throw const _ProbeFailure();
  }

  @override
  void add(List<int> data) {
    if (sent || bytes.length + data.length > 32768) throw const _ProbeFailure();
    bytes.addAll(data);
  }

  @override
  Future<void> addStream(Stream<List<int>> stream) async {
    await for (final b in stream) {
      add(b);
    }
  }

  @override
  void write(Object? value) => add(utf8.encode('$value'));
  @override
  void writeAll(Iterable objects, [String separator = '']) =>
      write(objects.join(separator));
  @override
  void writeln([Object? value = '']) => write('$value\n');
  @override
  void writeCharCode(int value) => write(String.fromCharCode(value));
  @override
  Future<void> flush() async {}
  @override
  Future<HttpClientResponse> close() async {
    if (sent || tap.ended) throw const _ProbeFailure();
    tap.request(bytes);
    sent = true;
    inner.add(bytes);
    bytes.clear();
    final response = await inner.close();
    tap.status = response.statusCode;
    return _ProbeResponse(response, tap);
  }

  @override
  Future<HttpClientResponse> get done => inner.done;
  @override
  void abort([Object? exception, StackTrace? stack]) =>
      inner.abort(const _ProbeFailure());
  @override
  void addError(Object error, [StackTrace? stack]) => abort();
  @override
  dynamic noSuchMethod(Invocation invocation) => throw const _ProbeFailure();
}

final class _ProbeResponse extends Stream<List<int>>
    implements HttpClientResponse {
  _ProbeResponse(this.inner, this.tap);
  final HttpClientResponse inner;
  final _Tap tap;
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return inner
        .transform(
          StreamTransformer<List<int>, List<int>>.fromHandlers(
            handleData: (data, sink) {
              tap.data(data);
              sink.add(data);
            },
            handleError: (Object error, StackTrace stack, sink) {
              tap.error();
              sink.addError(error, stack);
            },
            handleDone: (sink) {
              tap.done();
              sink.close();
            },
          ),
        )
        .listen(
          onData,
          onError: onError,
          onDone: onDone,
          cancelOnError: cancelOnError,
        );
  }

  @override
  int get statusCode => inner.statusCode;
  @override
  String get reasonPhrase => inner.reasonPhrase;
  @override
  int get contentLength => inner.contentLength;
  @override
  HttpHeaders get headers => inner.headers;
  @override
  bool get persistentConnection => inner.persistentConnection;
  @override
  bool get isRedirect => inner.isRedirect;
  @override
  List<RedirectInfo> get redirects => inner.redirects;
  @override
  HttpClientResponseCompressionState get compressionState =>
      inner.compressionState;
  @override
  HttpConnectionInfo? get connectionInfo => inner.connectionInfo;
  @override
  List<Cookie> get cookies => inner.cookies;
  @override
  dynamic noSuchMethod(Invocation invocation) => throw const _ProbeFailure();
}
