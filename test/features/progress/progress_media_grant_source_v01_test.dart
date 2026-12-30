import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/config/supabase_config.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_private_media_controller.dart';
import 'package:noura/features/progress/data/progress_media_grant_source_v01.dart';
import 'package:noura/features/progress/data/progress_media_grant_http_v01.dart';
import 'package:noura/features/progress/data/progress_media_transport.dart';
import 'package:noura/features/progress/domain/progress.dart';

const owner = '00000000-0000-0000-0000-000000000001',
    photoId = '00000000-0000-0000-0000-000000000002',
    grantId = '00000000-0000-0000-0000-000000000003',
    nonce = '00000000-0000-0000-0000-000000000004';

class GrantHttp implements ProgressMediaHttp {
  int calls = 0;
  Map<String, dynamic>? sent;
  ProgressMediaCancellation? cancellation;
  final headers = <String, String>{
    'content-type': 'application/json',
    'cache-control': 'no-store, private, max-age=0',
    'pragma': 'no-cache',
    'expires': '0',
    'vary': 'Authorization',
    'x-content-type-options': 'nosniff',
  };
  final response = <String, dynamic>{
    'protocol': progressMediaGrantProtocol,
    'owner_id': owner,
    'photo_id': photoId,
    'version': 2,
    'grant_id': grantId,
    'grant_secret': List.filled(64, 'a').join(),
    'request_nonce': nonce,
    'ttl_ms': 60000,
    'remaining_ms': 50000,
  };
  Stream<List<int>>? body;
  int status = 200;
  @override
  Future<ProgressMediaHttpResponse> post({
    required Uri uri,
    required Map<String, String> headers,
    required String body,
    required ProgressMediaCancellation cancellation,
  }) async {
    calls++;
    this.cancellation = cancellation;
    sent = jsonDecode(body) as Map<String, dynamic>;
    expect(
      uri.toString(),
      '$progressMediaOrigin/functions/v1/progress-media/grant',
    );
    expect(headers['authorization'], 'Bearer synthetic.jwt.signature');
    return ProgressMediaHttpResponse(
      status: status,
      headers: this.headers,
      body: this.body ?? Stream.value(utf8.encode(jsonEncode(response))),
    );
  }
}

void main() {
  late GrantHttp http;
  late HttpProgressMediaGrantSource source;
  late ProgressMediaLease lease;
  late ProgressPhoto photo;
  bool current = true;
  setUp(() {
    current = true;
    http = GrantHttp();
    final scope = ProgressSessionScope(
      ownerId: owner,
      isCurrent: () => current,
    );
    lease = ProgressMediaLease(
      scope: scope,
      bearer: 'synthetic.jwt.signature',
      isCurrent: () => current,
    );
    photo = ProgressPhoto(
      id: photoId,
      ownerId: owner,
      date: ProgressDate.parse('2026-12-07'),
      version: 2,
      state: ProgressPhotoState.ready,
    );
    source = HttpProgressMediaGrantSource(
      config: const SupabaseConfig(
        url: progressMediaOrigin,
        publishableKey: 'sb_publishable_synthetic',
      ),
      http: http,
      bearerFor: (_) => 'synthetic.jwt.signature',
      nonceFactory: () => nonce,
    );
  });
  tearDown(() => source.dispose());
  test(
    'bound ephemeral grant produced; request contains no owner/path/TTL/secret',
    () async {
      final grant = await source.acquire(lease, photo);
      expect(grant.id, grantId);
      expect(grant.validFor, const Duration(seconds: 50));
      expect(grant.toString(), 'ProgressMediaGrant(redacted)');
      expect(http.sent!.keys.toSet(), {
        'protocol',
        'photo_id',
        'expected_version',
        'request_nonce',
      });
      expect(http.cancellation!.cancelled, isTrue);
      expect(http.calls, 1);
    },
  );
  for (final field in [
    'owner_id',
    'photo_id',
    'version',
    'grant_id',
    'grant_secret',
    'request_nonce',
    'ttl_ms',
    'remaining_ms',
    'protocol',
  ]) {
    test('wrong response binding $field denied without retry', () async {
      http.response[field] = 'wrong';
      await expectLater(
        source.acquire(lease, photo),
        throwsA(isA<ProgressMediaFailure>()),
      );
      expect(http.calls, 1);
      expect(http.cancellation!.cancelled, isTrue);
    });
  }
  for (final status in [302, 401, 404, 503]) {
    test('HTTP$status uncertain mint never retried', () async {
      http.status = status;
      await expectLater(
        source.acquire(lease, photo),
        throwsA(isA<ProgressMediaFailure>()),
      );
      expect(http.calls, 1);
    });
  }
  test('body over4096 denied before append', () async {
    http.body = Stream.value(List.filled(4097, 65));
    await expectLater(
      source.acquire(lease, photo),
      throwsA(isA<ProgressMediaFailure>()),
    );
  });
  test('lease revoked while response pending never publishes grant', () async {
    final listening = Completer<void>();
    final stream = StreamController<List<int>>(
      onListen: () => listening.complete(),
    );
    http.body = stream.stream;
    final result = expectLater(
      source.acquire(lease, photo),
      throwsA(isA<ProgressMediaFailure>()),
    );
    await listening.future;
    current = false;
    stream.add(utf8.encode(jsonEncode(http.response)));
    await stream.close();
    await result;
  });
  test('dispose cancels pending grant stream', () async {
    final listening = Completer<void>();
    final stream = StreamController<List<int>>(
      onListen: () => listening.complete(),
    );
    http.body = stream.stream;
    final result = expectLater(
      source.acquire(lease, photo),
      throwsA(isA<ProgressMediaFailure>()),
    );
    await listening.future;
    source.dispose();
    expect(http.cancellation!.cancelled, isTrue);
    stream.add([]);
    await stream.close();
    await result;
  });
  test(
    'stale lease and alternate native endpoint blocked before network',
    () async {
      current = false;
      await expectLater(
        source.acquire(lease, photo),
        throwsA(isA<ProgressMediaFailure>()),
      );
      expect(http.calls, 0);
      final native = createProgressMediaGrantHttp();
      await expectLater(
        native.post(
          uri: Uri.parse('https://evil.invalid'),
          headers: {},
          body: '{}',
          cancellation: ProgressMediaCancellation(),
        ),
        throwsA(isA<ProgressMediaFailure>()),
      );
    },
  );
}
