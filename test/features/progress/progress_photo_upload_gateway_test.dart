import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/config/supabase_config.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_photo_submission.dart';
import 'package:noura/features/progress/data/progress_media_transport.dart';
import 'package:noura/features/progress/data/progress_photo_upload_gateway.dart';
import 'package:noura/features/progress/data/progress_photo_upload_http.dart';
import 'package:noura/features/progress/data/supabase_progress_gateway.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'progress_photo_journal_test.dart'
    show photoTestId, photoTestIntent, photoTestBackend;

class PhotoCredentials implements ProgressMediaCredentials {
  int captures = 0;
  bool active = true;
  @override
  ProgressMediaLease capture(ProgressSessionScope scope) {
    captures++;
    return ProgressMediaLease(
      scope: scope,
      bearer: 'e30.e30.c2ln',
      isCurrent: () => active,
    );
  }
}

class PhotoHttp implements ProgressPhotoUploadHttp {
  Future<ProgressMediaHttpResponse> Function(
    Uri,
    Map<String, String>,
    Uint8List,
    ProgressMediaCancellation,
  )?
  callback;
  int calls = 0;
  @override
  Future<ProgressMediaHttpResponse> post({
    required Uri uri,
    required Map<String, String> headers,
    required Uint8List body,
    required ProgressMediaCancellation cancellation,
  }) async {
    calls++;
    return await callback!(uri, headers, body, cancellation);
  }
}

Map<String, Object> envelope({String outcome = 'APPLIED'}) => {
  'protocol': progressPhotoUploadProtocol,
  'owner_id': photoTestId(1),
  'photo_id': photoTestId(3),
  'request_id': photoTestId(9),
  'outcome': outcome,
  if (outcome == 'APPLIED') 'version': 3,
};
ProgressMediaHttpResponse response({
  Object? value,
  String? raw,
  Map<String, String>? headers,
  int status = 200,
  Stream<List<int>>? body,
}) => ProgressMediaHttpResponse(
  status: status,
  headers:
      headers ??
      {
        'content-type': 'application/json',
        'cache-control': 'no-store, private',
      },
  body:
      body ?? Stream.value(utf8.encode(raw ?? jsonEncode(value ?? envelope()))),
);

void main() {
  late PhotoCredentials credentials;
  late PhotoHttp http;
  late HttpProgressPhotoUploadGateway gateway;
  late ProgressSessionScope scope;
  setUp(() {
    credentials = PhotoCredentials();
    http = PhotoHttp();
    scope = ProgressSessionScope(
      ownerId: photoTestId(1),
      isCurrent: () => true,
    );
    gateway = HttpProgressPhotoUploadGateway.forTesting(
      backend: photoTestBackend,
      credentials: credentials,
      bearerFor: (_) => 'e30.e30.c2ln',
      http: http,
      requestId: () => photoTestId(9),
    );
  });
  tearDown(() {
    gateway.dispose();
  });
  test(
    'native production port denies before opening a client; test routes cannot address Storage',
    () async {
      await expectLater(
        createProgressPhotoUploadHttp().post(
          uri: Uri.parse(
            '$progressMediaOrigin/functions/v1/progress-media/upload',
          ),
          headers: {},
          body: Uint8List(0),
          cancellation: ProgressMediaCancellation(),
        ),
        throwsA(isA<ProgressPhotoSubmissionFailure>()),
      );
      await expectLater(
        createProgressPhotoUploadHttpForLoopback(
          Uri.parse(photoTestBackend),
        ).post(
          uri: Uri.parse('$photoTestBackend/storage/v1/object/private'),
          headers: {},
          body: Uint8List(0),
          cancellation: ProgressMediaCancellation(),
        ),
        throwsA(isA<ProgressPhotoSubmissionFailure>()),
      );
    },
  );
  test('body length mismatch cannot produce a receipt', () async {
    http.callback = (_, _, _, _) async => response(
      headers: {
        'content-type': 'application/json',
        'cache-control': 'no-store',
        'content-length': '1',
      },
    );
    await expectLater(
      gateway.reconcile(scope, photoTestIntent()),
      throwsA(isA<ProgressPhotoSubmissionFailure>()),
    );
  });
  test(
    'production gateway and SDK factory are default-closed with zero credential/HTTP calls',
    () async {
      gateway = HttpProgressPhotoUploadGateway(
        config: const SupabaseConfig(
          url: progressMediaOrigin,
          publishableKey: 'sb_publishable_SYNTHETIC',
        ),
        credentials: credentials,
        bearerFor: (_) => throw StateError('NO_BEARER'),
        http: http,
      );
      final intent = ProgressPhotoIntent(
        backend: progressMediaOrigin,
        ownerId: scope.ownerId,
        photoId: photoTestId(3),
        date: photoTestIntent().date,
        timezone: 'UTC',
        preferenceVersion: 1,
      );
      await expectLater(
        gateway.submit(scope, intent, Uint8List.fromList([1])),
        throwsA(isA<ProgressPhotoSubmissionFailure>()),
      );
      expect([credentials.captures, http.calls], [0, 0]);
      final client = SupabaseClient(
        progressMediaOrigin,
        'sb_publishable_SYNTHETIC',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      final source = SupabaseProgressSessionSource(client);
      try {
        final sdk = HttpProgressPhotoUploadGateway.fromSdk(
          config: const SupabaseConfig(
            url: progressMediaOrigin,
            publishableKey: 'sb_publishable_SYNTHETIC',
          ),
          client: client,
          source: source,
          http: http,
        );
        expect(sdk.isEnabled, isFalse);
        sdk.dispose();
      } finally {
        source.dispose();
        await client.dispose();
      }
    },
  );
  test(
    'loopback hook rejects DEV, DNS localhost, path, query and userinfo',
    () {
      for (final backend in [
        progressMediaOrigin,
        'http://localhost:1',
        'http://127.0.0.1:1/path',
        'http://127.0.0.1:1?x=y',
        'http://user@127.0.0.1:1',
      ]) {
        expect(
          () => HttpProgressPhotoUploadGateway.forTesting(
            backend: backend,
            credentials: credentials,
            bearerFor: (_) => 'e30.e30.c2ln',
            http: http,
          ),
          throwsA(isA<ProgressPhotoSubmissionFailure>()),
        );
        expect(
          () => createProgressPhotoUploadHttpForLoopback(Uri.parse(backend)),
          throwsA(isA<ProgressPhotoSubmissionFailure>()),
        );
      }
    },
  );
  test(
    'binary submit sends exact metadata, owns its copy; recovery sends zero bytes and no form fields',
    () async {
      Uint8List? borrowed;
      http.callback = (uri, headers, body, cancel) async {
        expect(headers['authorization'], 'Bearer e30.e30.c2ln');
        expect(headers['apikey'], 'sb_publishable_SYNTHETIC');
        expect(
          headers.keys.any((k) => k.contains('owner') || k.contains('path')),
          isFalse,
        );
        expect(headers['x-noura-request-id'], photoTestId(9));
        if (uri.path.endsWith('/upload')) {
          expect(headers['x-noura-photo-date'], '2026-12-09');
          expect(body, [137, 80, 78, 71]);
          borrowed = body;
        } else {
          expect(body, isEmpty);
          expect(headers.containsKey('x-noura-photo-date'), isFalse);
          expect(uri.path.endsWith('/reconcile'), isTrue);
        }
        return response();
      };
      final original = Uint8List.fromList([137, 80, 78, 71]);
      expect(
        (await gateway.submit(scope, photoTestIntent(), original)).outcome,
        ProgressPhotoUploadOutcome.applied,
      );
      expect(borrowed, everyElement(0));
      expect(original, [137, 80, 78, 71]);
      expect(
        (await gateway.reconcile(scope, photoTestIntent())).outcome,
        ProgressPhotoUploadOutcome.applied,
      );
      expect(http.calls, 2);
    },
  );
  for (final outcome in ['UNRESOLVED', 'REJECTED']) {
    test('$outcome does not become applied', () async {
      http.callback = (_, _, _, _) async =>
          response(value: envelope(outcome: outcome));
      expect(
        (await gateway.reconcile(scope, photoTestIntent())).outcome,
        outcome == 'UNRESOLVED'
            ? ProgressPhotoUploadOutcome.unresolved
            : ProgressPhotoUploadOutcome.rejected,
      );
    });
  }
  final mutations = <String, void Function(Map<String, Object>)>{
    'owner': (j) => j['owner_id'] = photoTestId(2),
    'photo': (j) => j['photo_id'] = photoTestId(4),
    'nonce': (j) => j['request_id'] = photoTestId(8),
    'version': (j) => j['version'] = 4,
    'protocol': (j) => j['protocol'] = 'other',
    'extra': (j) => j['object_url'] = 'https://untrusted.invalid/',
    'outcome': (j) => j['outcome'] = 'NOT_FOUND',
  };
  for (final change in mutations.entries) {
    test('rejects wrong response ${change.key}', () async {
      final json = envelope();
      change.value(json);
      http.callback = (_, _, _, _) async => response(value: json);
      await expectLater(
        gateway.reconcile(scope, photoTestIntent()),
        throwsA(isA<ProgressPhotoSubmissionFailure>()),
      );
    });
  }
  for (final raw in [
    '{"outcome":"APPLIED","outcome":"UNRESOLVED"}',
    '{"owner\\u005fid":"x"}',
    '[]',
    '{"payload":{}}',
    '{"outcome":true}',
    '{"protocol":"x",}',
  ]) {
    test('strict malformed/duplicate response denied: $raw', () async {
      http.callback = (_, _, _, _) async => response(raw: raw);
      await expectLater(
        gateway.reconcile(scope, photoTestIntent()),
        throwsA(isA<ProgressPhotoSubmissionFailure>()),
      );
    });
  }
  for (final extra in [
    {'location': 'https://untrusted.invalid/'},
    {'set-cookie': 'SYNTHETIC'},
    {'content-encoding': 'gzip'},
    {'cache-control': 'private, max-age=60'},
    {'content-length': '4097'},
    {'content-length': '-1'},
  ]) {
    test('unsafe headers denied and body canceled $extra', () async {
      final canceled = Completer<void>();
      final stream = StreamController<List<int>>(
        onCancel: () => canceled.complete(),
      );
      http.callback = (_, _, _, _) async => response(
        headers: {
          'content-type': 'application/json',
          'cache-control': 'no-store',
          ...extra,
        },
        body: stream.stream,
      );
      await expectLater(
        gateway.reconcile(scope, photoTestIntent()),
        throwsA(isA<ProgressPhotoSubmissionFailure>()),
      );
      await canceled.future.timeout(const Duration(seconds: 2));
      await stream.close();
    });
  }
  test('oversized/invalid UTF8/status error cannot return applied', () async {
    for (final value in [
      response(body: Stream.value(Uint8List(4097))),
      response(body: Stream.value([255])),
      response(status: 500),
    ]) {
      http.callback = (_, _, _, _) async => value;
      await expectLater(
        gateway.reconcile(scope, photoTestIntent()),
        throwsA(isA<ProgressPhotoSubmissionFailure>()),
      );
    }
  });
  test(
    'stale lease after response suppresses receipt and cancels body',
    () async {
      final canceled = Completer<void>(),
          stream = StreamController<List<int>>(
            onCancel: () => canceled.complete(),
          );
      http.callback = (_, _, _, _) async {
        credentials.active = false;
        return response(body: stream.stream);
      };
      await expectLater(
        gateway.reconcile(scope, photoTestIntent()),
        throwsA(isA<ProgressPhotoSubmissionFailure>()),
      );
      await canceled.future.timeout(const Duration(seconds: 2));
      await stream.close();
    },
  );
  test(
    'disposal cancels pending HTTP, ignores late response and releases body',
    () async {
      final entered = Completer<void>(),
          done = Completer<ProgressMediaHttpResponse>(),
          canceled = Completer<void>();
      final stream = StreamController<List<int>>(
        onCancel: () => canceled.complete(),
      );
      http.callback = (_, _, _, cancel) {
        entered.complete();
        return done.future;
      };
      final pending = gateway.reconcile(scope, photoTestIntent());
      final checked = expectLater(
        pending,
        throwsA(isA<ProgressPhotoSubmissionFailure>()),
      );
      await entered.future;
      gateway.dispose();
      await checked;
      done.complete(response(body: stream.stream));
      await canceled.future.timeout(const Duration(seconds: 2));
      await stream.close();
    },
  );
  test(
    'timeout cancels one request; does not retry or renew deadline',
    () async {
      gateway.dispose();
      gateway = HttpProgressPhotoUploadGateway.forTesting(
        backend: photoTestBackend,
        credentials: credentials,
        bearerFor: (_) => 'e30.e30.c2ln',
        http: http,
        requestId: () => photoTestId(9),
        timeout: const Duration(seconds: 1),
      );
      final never = Completer<ProgressMediaHttpResponse>();
      ProgressMediaCancellation? cancel;
      http.callback = (_, _, _, c) {
        cancel = c;
        return never.future;
      };
      await expectLater(
        gateway.reconcile(scope, photoTestIntent()),
        throwsA(isA<ProgressPhotoSubmissionFailure>()),
      );
      expect(cancel!.cancelled, isTrue);
      expect(http.calls, 1);
      never.complete(response());
    },
  );
  test(
    'native port only uses explicit loopback route; no redirect follow or cookie replay',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      var requests = 0;
      final bodySeen = Completer<List<int>>();
      final subscription = server.listen((request) async {
        requests++;
        bodySeen.complete(
          await request.fold<List<int>>([], (a, b) => a..addAll(b)),
        );
        request.response.statusCode = 302;
        request.response.headers.set(
          'location',
          'http://127.0.0.1:${server.port}/wrong',
        );
        await request.response.close();
      });
      final base = 'http://127.0.0.1:${server.port}';
      gateway.dispose();
      gateway = HttpProgressPhotoUploadGateway.forTesting(
        backend: base,
        credentials: credentials,
        bearerFor: (_) => 'e30.e30.c2ln',
        http: createProgressPhotoUploadHttpForLoopback(Uri.parse(base)),
        requestId: () => photoTestId(9),
      );
      final old = photoTestIntent();
      final intent = ProgressPhotoIntent(
        backend: base,
        ownerId: old.ownerId,
        photoId: old.photoId,
        date: old.date,
        timezone: old.timezone,
        preferenceVersion: old.preferenceVersion,
      );
      try {
        await expectLater(
          gateway.submit(scope, intent, Uint8List.fromList([1, 2, 3])),
          throwsA(isA<ProgressPhotoSubmissionFailure>()),
        );
        expect(await bodySeen.future, [1, 2, 3]);
        expect(requests, 1);
      } finally {
        gateway.dispose();
        await subscription.cancel();
        await server.close(force: true);
      }
    },
  );
}
