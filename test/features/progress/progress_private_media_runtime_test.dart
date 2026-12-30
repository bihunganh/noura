import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/config/supabase_config.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_media_host_binding.dart';
import 'package:noura/features/progress/application/progress_media_providers.dart';
import 'package:noura/features/progress/application/progress_private_media_controller.dart';
import 'package:noura/features/progress/data/progress_media_grant_source_v01.dart';
import 'package:noura/features/progress/data/progress_media_transport.dart';
import 'package:noura/features/progress/data/progress_private_media_runtime.dart';
import 'package:noura/features/progress/data/supabase_progress_gateway.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'progress_host_binding_test.dart' show Source, signedIn;

String id(int n) => '00000000-0000-0000-0000-${n.toString().padLeft(12, '0')}';
final owner = id(1), other = id(2);
const config = SupabaseConfig(
  url: progressMediaOrigin,
  publishableKey: 'sb_publishable_synthetic',
);
final range = ProgressRange(
  ProgressDate.parse('2026-12-01'),
  ProgressDate.parse('2026-12-06'),
);
List<ProgressPhoto> photos(String who) => [
  for (var i = 0; i < 2; i++)
    ProgressPhoto(
      id: id((who == owner ? 10 : 20) + i),
      ownerId: who,
      date: ProgressDate.parse(i == 0 ? '2026-12-01' : '2026-12-06'),
      version: 1,
      state: ProgressPhotoState.ready,
    ),
];

class Credentials implements ProgressMediaCredentials {
  Credentials(this.currentScope);
  ProgressSessionScope? Function() currentScope;
  int captures = 0;
  @override
  ProgressMediaLease capture(ProgressSessionScope scope) {
    captures++;
    if (!identical(currentScope(), scope) || !scope.isCurrent()) {
      throw const ProgressMediaFailure();
    }
    return ProgressMediaLease(
      scope: scope,
      bearer: 'synthetic.jwt.signature',
      isCurrent: () => identical(currentScope(), scope) && scope.isCurrent(),
    );
  }
}

class Wire implements ProgressMediaHttp {
  Wire(this.grant, this.events);
  final bool grant;
  final List<String> events;
  final cancellations = <ProgressMediaCancellation>[];
  final entered = Completer<void>();
  Future<void> Function()? wait;
  void Function(Map<String, String>, Map<String, dynamic>)? mutate;
  int calls = 0, status = 200;
  @override
  Future<ProgressMediaHttpResponse> post({
    required Uri uri,
    required Map<String, String> headers,
    required String body,
    required ProgressMediaCancellation cancellation,
  }) async {
    calls++;
    events.add(grant ? 'grant' : 'read');
    cancellations.add(cancellation);
    final request = jsonDecode(body) as Map<String, dynamic>;
    expect(
      uri.toString(),
      '$progressMediaOrigin/functions/v1/progress-media/${grant ? 'grant' : 'read'}',
    );
    expect(headers['authorization'], 'Bearer synthetic.jwt.signature');
    expect(headers['apikey'], 'sb_publishable_synthetic');
    expect(headers['cache-control'], 'no-store');
    final who =
        (request['photo_id'] as String) == id(10) ||
            (request['photo_id'] as String) == id(11)
        ? owner
        : other;
    final reply = <String, dynamic>{
      'protocol': progressMediaGrantProtocol,
      'owner_id': who,
      'photo_id': request['photo_id'],
      'version': request['expected_version'],
      'grant_id': id(40),
      'grant_secret': List.filled(64, 'a').join(),
      'request_nonce': request['request_nonce'],
      'ttl_ms': 60000,
      'remaining_ms': 50000,
    };
    final responseHeaders = <String, String>{
      'content-type': grant ? 'application/json' : 'image/jpeg',
      'cache-control': 'no-store, private, max-age=0',
      'pragma': 'no-cache',
      'expires': '0',
      'vary': 'Authorization',
      'x-content-type-options': 'nosniff',
      if (!grant) ...{
        'x-noura-media-protocol': progressMediaProtocol,
        'x-noura-request-nonce': request['request_nonce'] as String,
        'x-noura-photo-id': request['photo_id'] as String,
        'x-noura-photo-version': '${request['expected_version']}',
        'x-noura-media-budget-ms': '49000',
        'content-length': '6',
      },
    };
    if (!entered.isCompleted) entered.complete();
    await wait?.call();
    mutate?.call(responseHeaders, reply);
    return ProgressMediaHttpResponse(
      status: status,
      headers: responseHeaders,
      body: Stream.value(
        grant ? utf8.encode(jsonEncode(reply)) : [255, 216, 1, 2, 255, 217],
      ),
    );
  }
}

class Reader implements ProgressReadGateway {
  @override
  Future<ProgressReadResult> read(
    ProgressSessionScope scope,
    ProgressRange range,
  ) async => ProgressReadResult(
    scope: scope,
    snapshot: ProgressSnapshot(
      ownerId: scope.ownerId,
      range: range,
      revision: 'synthetic-saved',
      phases: [],
      metrics: [],
      photos: photos(scope.ownerId),
    ),
  );
}

void main() {
  late ProgressSessionScope scope;
  late Credentials credentials;
  late Wire grant, read;
  late ProgressPrivateMediaRuntime runtime;
  late ProgressPrivateMediaController media;
  late List<String> events;
  late bool current;
  var nonce = 0;
  setUp(() {
    nonce = 0;
    current = true;
    scope = ProgressSessionScope(ownerId: owner, isCurrent: () => current);
    credentials = Credentials(() => scope);
    events = [];
    grant = Wire(true, events);
    read = Wire(false, events);
    runtime = ProgressPrivateMediaRuntime.forTesting(
      config: config,
      credentials: credentials,
      bearerFor: (lease) {
        if (!lease.isCurrent()) throw const ProgressMediaFailure();
        return 'synthetic.jwt.signature';
      },
      grantHttp: grant,
      readHttp: read,
      nonceFactory: () => id(100 + (nonce++)),
    );
    media = ProgressPrivateMediaController(gateway: runtime);
    media.bind(
      scope,
      ProgressSnapshot(
        ownerId: owner,
        range: range,
        revision: 'synthetic',
        phases: [],
        metrics: [],
        photos: photos(owner),
      ),
    );
  });
  tearDown(() {
    media.dispose();
    runtime.dispose();
  });

  test('composition is lazy; default app still has no media gateway', () {
    expect(events, isEmpty);
    expect(credentials.captures, 0);
    expect(runtime.toString(), 'ProgressPrivateMediaRuntime(redacted)');
    final container = ProviderContainer();
    try {
      expect(container.read(progressPrivateMediaGatewayProvider), isNull);
    } finally {
      container.dispose();
    }
  });
  test(
    'two-date selection composes actual grant/read adapters with exact no-store binding',
    () async {
      expect(await media.selectPair(id(10), id(11)), isTrue);
      expect(events, ['grant', 'read', 'grant', 'read']);
      expect(credentials.captures, 2);
      expect(media.state.phase, ProgressPrivateMediaPhase.ready);
      expect(media.state.frames.length, 2);
      for (final frame in media.state.frames) {
        expect(frame.imageBytes, [255, 216, 1, 2, 255, 217]);
      }
      expect(
        [
          ...grant.cancellations,
          ...read.cancellations,
        ].every((c) => c.cancelled),
        isTrue,
      );
    },
  );
  test(
    'tracked app host clears loaded frames synchronously on logout',
    () async {
      final source = Source()..value = scope,
          auth = ValueNotifier(signedIn(owner));
      final bindings = ProgressMediaSnapshotBindings();
      final progress = ProgressController(
        gateway: bindings.track(Reader()),
        initialRange: range,
        idFactory: () => id(80),
      );
      final host = ProgressMediaHostBinding(
        progress: progress,
        media: media,
        auth: auth,
        bindings: bindings,
        source: source,
      );
      try {
        await progress.bind(scope);
        expect(await media.selectPair(id(10), id(11)), isTrue);
        final frame = media.state.frames.first, held = frame.imageBytes!;
        auth.value = const AuthSessionState(status: AuthStatus.signedOut);
        expect(media.state.phase, ProgressPrivateMediaPhase.locked);
        expect(frame.imageBytes, isNull);
        expect(held.every((v) => v == 0), isTrue);
        expect(events.length, 4);
      } finally {
        host.dispose();
        progress.dispose();
        source.dispose();
        auth.dispose();
      }
    },
  );
  for (final sameOwner in [false, true]) {
    test(
      'pending old grant cannot become a read after session replacement sameOwner=$sameOwner',
      () async {
        final release = Completer<void>();
        grant.wait = () => release.future;
        final old = media.selectPair(id(10), id(11));
        await grant.entered.future;
        current = false;
        scope = ProgressSessionScope(
          ownerId: sameOwner ? owner : other,
          isCurrent: () => true,
        );
        media.bind(
          scope,
          ProgressSnapshot(
            ownerId: scope.ownerId,
            range: range,
            revision: 'replacement',
            phases: [],
            metrics: [],
            photos: photos(scope.ownerId),
          ),
        );
        release.complete();
        expect(await old, isFalse);
        expect(read.calls, 0);
        expect(media.state.phase, ProgressPrivateMediaPhase.idle);
        grant.wait = null;
        final selected = photos(scope.ownerId);
        expect(
          await media.selectPair(selected.first.id, selected.last.id),
          isTrue,
        );
        expect(
          media.state.frames.every((f) => f.photo.ownerId == scope.ownerId),
          isTrue,
        );
      },
    );
  }
  test(
    'late image response after account switch cannot expose old bytes',
    () async {
      final release = Completer<void>();
      read.wait = () => release.future;
      final old = media.selectPair(id(10), id(11));
      await read.entered.future;
      current = false;
      scope = ProgressSessionScope(ownerId: other, isCurrent: () => true);
      media.bind(
        scope,
        ProgressSnapshot(
          ownerId: other,
          range: range,
          revision: 'B',
          phases: [],
          metrics: [],
          photos: photos(other),
        ),
      );
      release.complete();
      expect(await old, isFalse);
      expect(media.state.frames, isEmpty);
      expect(media.state.choices.every((p) => p.ownerId == other), isTrue);
      expect(events, ['grant', 'read']);
    },
  );
  test('dispose cancels grant and blocks any later image request', () async {
    final release = Completer<void>();
    grant.wait = () => release.future;
    final pending = media.selectPair(id(10), id(11));
    await grant.entered.future;
    runtime.dispose();
    expect(grant.cancellations.single.cancelled, isTrue);
    release.complete();
    expect(await pending, isFalse);
    expect(read.calls, 0);
    runtime.dispose();
    await expectLater(
      runtime.read(scope, photos(owner).first),
      throwsA(isA<ProgressMediaFailure>()),
    );
  });
  test(
    'dispose cancels in-flight image read; late response cannot publish a frame',
    () async {
      final release = Completer<void>();
      read.wait = () => release.future;
      final pending = media.selectPair(id(10), id(11));
      await read.entered.future;
      runtime.dispose();
      expect(read.cancellations.single.cancelled, isTrue);
      release.complete();
      expect(await pending, isFalse);
      expect(media.state.frames, isEmpty);
      expect(events, ['grant', 'read']);
    },
  );
  for (final field in ['cache-control', 'request_nonce', 'owner_id']) {
    test('grant binding failure $field stops before image transport', () async {
      grant.mutate = (headers, reply) {
        if (field == 'cache-control') {
          headers[field] = 'public';
        } else {
          reply[field] = 'wrong';
        }
      };
      expect(await media.selectPair(id(10), id(11)), isFalse);
      expect(read.calls, 0);
      expect(media.state.frames, isEmpty);
      expect(grant.calls, 1);
    });
  }
  test('second image failure exposes no partial pair and no retry', () async {
    read.mutate = (headers, reply) {
      if (read.calls == 2) headers['x-noura-media-budget-ms'] = '60001';
    };
    expect(await media.selectPair(id(10), id(11)), isFalse);
    expect(events, ['grant', 'read', 'grant', 'read']);
    expect(media.state.frames, isEmpty);
    expect(media.state.phase, ProgressPrivateMediaPhase.failed);
  });
  test('invalid pair or stale scope makes zero grant/read requests', () async {
    expect(await media.selectPair(id(10), id(10)), isFalse);
    expect(events, isEmpty);
    current = false;
    await expectLater(
      runtime.read(scope, photos(owner).first),
      throwsA(isA<ProgressMediaFailure>()),
    );
    expect(events, isEmpty);
  });
  test(
    'production factory rejects desktop, creates no native HTTP request on Android construction',
    () async {
      final client = SupabaseClient(
        'http://127.0.0.1:9',
        'sb_publishable_synthetic',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      final source = SupabaseProgressSessionSource(client);
      final previous = debugDefaultTargetPlatformOverride;
      var clients = 0;
      try {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        expect(
          () => ProgressPrivateMediaRuntime.fromSdk(
            config: config,
            client: client,
            source: source,
          ),
          throwsA(isA<ProgressMediaFailure>()),
        );
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        await HttpOverrides.runZoned(
          () async {
            final value = ProgressPrivateMediaRuntime.fromSdk(
              config: config,
              client: client,
              source: source,
            );
            value.dispose();
          },
          createHttpClient: (_) {
            clients++;
            throw StateError('NETWORK_FORBIDDEN');
          },
        );
        expect(clients, 0);
      } finally {
        debugDefaultTargetPlatformOverride = previous;
        source.dispose();
        await client.dispose();
      }
    },
  );
}
