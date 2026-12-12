import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/config/supabase_config.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_private_media_controller.dart';
import 'package:noura/features/progress/data/progress_media_transport.dart';
import 'package:noura/features/progress/domain/progress.dart';

const owner = '618d36e7-fbef-4ae2-91f4-48f05e3e9a1e';
const photoId = '00000000-0000-0000-0000-000000000002';
const grantId = '00000000-0000-0000-0000-000000000003';
const nonce = '00000000-0000-0000-0000-000000000004';
const config = SupabaseConfig(
  url: progressMediaOrigin,
  publishableKey: 'sb_publishable_synthetic',
);

class Credentials implements ProgressMediaCredentials {
  bool current = true;
  @override
  ProgressMediaLease capture(ProgressSessionScope scope) => ProgressMediaLease(
    scope: scope,
    bearer: 'synthetic.jwt.signature',
    isCurrent: () => current,
  );
}

class Grants implements ProgressMediaGrantSource {
  int calls = 0;
  ProgressMediaGrant Function(ProgressPhoto)? factory;
  @override
  Future<ProgressMediaGrant> acquire(
    ProgressMediaLease lease,
    ProgressPhoto photo,
  ) async {
    calls++;
    return factory?.call(photo) ??
        ProgressMediaGrant(
          ownerId: owner,
          photoId: photo.id,
          version: photo.version,
          id: grantId,
          secret: List.filled(64, 'a').join(),
          validFor: const Duration(seconds: 60),
        );
  }
}

class Http implements ProgressMediaHttp {
  final dispatched = Completer<void>();
  int calls = 0;
  Map<String, dynamic>? sent;
  ProgressMediaCancellation? cancellation;
  final headers = <String, String>{
    'content-type': 'image/jpeg',
    'cache-control': 'no-store, private, max-age=0',
    'pragma': 'no-cache',
    'expires': '0',
    'vary': 'Authorization',
    'x-content-type-options': 'nosniff',
    'x-noura-media-protocol': progressMediaProtocol,
    'x-noura-request-nonce': nonce,
    'x-noura-photo-id': photoId,
    'x-noura-photo-version': '1',
    'x-noura-media-budget-ms': '50000',
    'content-length': '6',
  };
  int status = 200;
  Stream<List<int>> body = Stream.value([255, 216, 1, 2, 255, 217]);
  @override
  Future<ProgressMediaHttpResponse> post({
    required Uri uri,
    required Map<String, String> headers,
    required String body,
    required ProgressMediaCancellation cancellation,
  }) async {
    calls++;
    if (!dispatched.isCompleted) dispatched.complete();
    this.cancellation = cancellation;
    sent = jsonDecode(body) as Map<String, dynamic>;
    expect(
      uri.toString(),
      '$progressMediaOrigin/functions/v1/progress-media/read',
    );
    expect(headers['authorization'], 'Bearer synthetic.jwt.signature');
    expect(headers['cache-control'], 'no-store');
    return ProgressMediaHttpResponse(
      status: status,
      headers: this.headers,
      body: this.body,
    );
  }
}

void main() {
  late Credentials credentials;
  late Grants grants;
  late Http http;
  late ProgressMediaTransport transport;
  late ProgressSessionScope scope;
  late ProgressPhoto photo;
  setUp(() {
    credentials = Credentials();
    grants = Grants();
    http = Http();
    scope = ProgressSessionScope(ownerId: owner, isCurrent: () => true);
    photo = ProgressPhoto(
      id: photoId,
      ownerId: owner,
      date: ProgressDate.parse('2026-12-01'),
      version: 1,
      state: ProgressPhotoState.ready,
    );
    transport = ProgressMediaTransport(
      config: config,
      credentials: credentials,
      grants: grants,
      http: http,
      nonceFactory: () => nonce,
    );
  });
  tearDown(() => transport.dispose());
  test(
    'exact fixed-origin gateway request, bound no-store response and redacted objects',
    () async {
      final value = await transport.read(scope, photo);
      expect(value.ownerId, owner);
      expect(value.validFor, const Duration(seconds: 50));
      expect(http.sent!.keys.toSet(), {
        'protocol',
        'photo_id',
        'expected_version',
        'grant_id',
        'grant_secret',
        'request_nonce',
      });
      expect(http.cancellation!.cancelled, isTrue);
      expect(http.calls, 1);
      expect(grants.calls, 1);
      expect(value.toString(), 'ProgressMediaPayload(redacted)');
      value.dispose();
    },
  );
  for (final field in [
    'content-type',
    'cache-control',
    'pragma',
    'expires',
    'vary',
    'x-content-type-options',
    'x-noura-media-protocol',
    'x-noura-request-nonce',
    'x-noura-photo-id',
    'x-noura-photo-version',
    'x-noura-media-budget-ms',
  ]) {
    test('deny unbound response header $field and never retry', () async {
      http.headers[field] = 'wrong';
      await expectLater(
        transport.read(scope, photo),
        throwsA(isA<ProgressMediaFailure>()),
      );
      expect(http.calls, 1);
      expect(http.cancellation!.cancelled, isTrue);
    });
  }
  for (final status in [302, 400, 401, 404, 503]) {
    test('HTTP $status has no fallback/retry or raw body leak', () async {
      http.status = status;
      await expectLater(
        transport.read(scope, photo),
        throwsA(isA<ProgressMediaFailure>()),
      );
      expect(http.calls, 1);
    });
  }
  test(
    'oversized stream is rejected before copying next chunk, cancellation fires',
    () async {
      http.headers.remove('content-length');
      http.body = Stream.value(List.filled(5 * 1024 * 1024 + 1, 0));
      await expectLater(
        transport.read(scope, photo),
        throwsA(isA<ProgressMediaFailure>()),
      );
      expect(http.cancellation!.cancelled, isTrue);
    },
  );
  test('mismatched length and invalid JPEG framing never publish', () async {
    http.body = Stream.value([0, 0, 0, 0, 0, 0]);
    await expectLater(
      transport.read(scope, photo),
      throwsA(isA<ProgressMediaFailure>()),
    );
  });
  test(
    'lease revoked while body pending denies final publication without retry',
    () async {
      final listening = Completer<void>();
      final stream = StreamController<List<int>>(
        onListen: () => listening.complete(),
      );
      http.body = stream.stream;
      final result = transport.read(scope, photo);
      await listening.future;
      credentials.current = false;
      stream.add([255, 216, 1, 2, 255, 217]);
      await stream.close();
      await expectLater(result, throwsA(isA<ProgressMediaFailure>()));
      expect(http.calls, 1);
    },
  );
  test(
    'wrong owner/expired lease/disposed transport dispatch nothing',
    () async {
      credentials.current = false;
      await expectLater(
        transport.read(scope, photo),
        throwsA(isA<ProgressMediaFailure>()),
      );
      expect(grants.calls, 0);
      expect(http.calls, 0);
      transport.dispose();
      await expectLater(
        transport.read(scope, photo),
        throwsA(isA<ProgressMediaFailure>()),
      );
      expect(http.calls, 0);
    },
  );
  test(
    'dispose cancels an in-flight request before any late bytes can publish',
    () async {
      final listening = Completer<void>();
      final stream = StreamController<List<int>>(
        onListen: () => listening.complete(),
      );
      http.body = stream.stream;
      final result = expectLater(
        transport.read(scope, photo),
        throwsA(isA<ProgressMediaFailure>()),
      );
      await listening.future;
      transport.dispose();
      expect(http.cancellation!.cancelled, isTrue);
      stream.add([255, 216, 1, 2, 255, 217]);
      await stream.close();
      await result;
      expect(http.calls, 1);
    },
  );
  test('unknown capability owner is rejected before HTTP', () async {
    grants.factory = (p) => ProgressMediaGrant(
      ownerId: 'B',
      photoId: p.id,
      version: 1,
      id: grantId,
      secret: List.filled(64, 'a').join(),
      validFor: const Duration(seconds: 60),
    );
    await expectLater(
      transport.read(scope, photo),
      throwsA(isA<ProgressMediaFailure>()),
    );
    expect(http.calls, 0);
  });
  test('alternate origin/config or secret key cannot construct transport', () {
    for (final c in [
      const SupabaseConfig(
        url: 'https://evil.invalid',
        publishableKey: 'sb_publishable_x',
      ),
      const SupabaseConfig(
        url: progressMediaOrigin,
        publishableKey: 'sb_secret_x',
      ),
    ]) {
      expect(
        () => ProgressMediaTransport(
          config: c,
          credentials: credentials,
          grants: grants,
          http: http,
        ),
        throwsA(isA<ProgressMediaFailure>()),
      );
    }
  });
}
