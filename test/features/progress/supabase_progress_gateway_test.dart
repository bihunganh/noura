import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/config/progress_dev_origin.dart';
import 'package:noura/core/config/supabase_config.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_protocol.dart';
import 'package:noura/features/progress/data/supabase_progress_gateway.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../workout/supabase_workout_session_source_test.dart' as sdk;
import 'progress_sdk_fixtures.dart';

void main() {
  late HttpServer server;
  late SupabaseClient client;
  late SupabaseProgressSessionSource source;
  late SupabaseProgressGateway gateway;
  late SupabaseConfig config;
  late DateTime now;
  late List<Map<String, dynamic>> requests;
  late List<String?> tokens;
  late FutureOr<Map<String, dynamic>> Function(String, Map<String, dynamic>)
  respond;
  final range = ProgressRange(
    ProgressDate.parse('2026-12-06'),
    ProgressDate.parse('2026-12-06'),
  );
  Map<String, dynamic> context() => {
    'timezone': 'UTC',
    'preference_version': 1,
    'calendar': {
      'today': '2026-12-06',
      'issued_at': now.subtract(const Duration(seconds: 2)).toIso8601String(),
      'valid_until': now.add(const Duration(minutes: 2)).toIso8601String(),
    },
  };
  Future<void> install(String owner, String sid, {int revision = 0}) async {
    await client.auth.setInitialSession(
      jsonEncode({
        'access_token': sdk.jwt(
          owner,
          sid,
          DateTime.now().toUtc().add(const Duration(hours: 1)),
          revision: revision,
        ),
        'token_type': 'bearer',
        'refresh_token': 'synthetic',
        'user': {'id': owner},
      }),
    );
    await sdk.drain();
  }

  Map<String, dynamic> previewBody() => {
    'outcome': 'preview',
    'target': sdkTarget(),
    'warnings': [],
    'confirmation': {'preview_id': sdkPreviewId, 'secret': sdkSecret},
    'issued_at': now.subtract(const Duration(seconds: 2)).toIso8601String(),
    'expires_at': now.add(const Duration(minutes: 2)).toIso8601String(),
  };
  setUp(() async {
    now = DateTime.now().toUtc();
    requests = [];
    tokens = [];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    config = SupabaseConfig(
      url: 'http://127.0.0.1:${server.port}',
      publishableKey: 'sb_publishable_synthetic',
    );
    respond = (action, p) {
      final body = switch (action) {
        'context' => context(),
        'read' => {
          'context': context(),
          'snapshot': {
            'from': p['p_from'],
            'to': p['p_to'],
            'revision': 'a' * 64,
            'phases': [],
            'metrics': [sdkTarget()],
            'photos': [],
          },
        },
        'preview' => previewBody(),
        'execute' => {
          'outcome': 'applied',
          'replayed': false,
          'saved': sdkTarget(),
        },
        _ => {'outcome': 'not_found', 'known_not_applied': false},
      };
      return {
        'protocol': 'noura-progress-api-v1',
        'action': action,
        'owner_id': sdkOwner,
        'request_nonce': p['p_request_nonce'],
        'body': body,
        if (p.containsKey('p_command_key')) 'command_key': p['p_command_key'],
        if (p.containsKey('p_command_key'))
          'canonical_envelope': p['p_canonical_envelope'],
      };
    };
    server.listen((r) async {
      try {
        final p =
            jsonDecode(await utf8.decoder.bind(r).join())
                as Map<String, dynamic>;
        requests.add(p);
        tokens.add(r.headers.value('authorization'));
        const names = {
          'read_progress_context': 'context',
          'read_progress_snapshot': 'read',
          'preview_progress_mutation': 'preview',
          'execute_progress_mutation': 'execute',
          'lookup_progress_receipt': 'lookup',
        };
        final result = await respond(names[r.uri.pathSegments.last]!, p);
        r.response.headers.contentType = ContentType.json;
        r.response.write(jsonEncode(result));
        await r.response.close();
      } catch (_) {
        r.response.statusCode = 500;
        await r.response.close();
      }
    });
    client = SupabaseClient(
      config.url,
      config.publishableKey,
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    await install(sdkOwner, sdk.sidA);
    source = SupabaseProgressSessionSource(client);
    await sdk.drain();
    gateway = SupabaseProgressGateway.forTesting(
      config: config,
      source: source,
      clock: () => now,
      allowLoopbackMutations: true,
    );
  });
  tearDown(() async {
    gateway.dispose();
    source.dispose();
    await client.dispose();
    await server.close(force: true);
  });

  void bindIssueWait(Future<void> Function(Duration) wait) {
    gateway.dispose();
    gateway = SupabaseProgressGateway.forTesting(
      config: config,
      source: source,
      clock: () => now,
      allowLoopbackMutations: true,
      waitForIssuedTime: true,
      issueWait: wait,
    );
  }

  void futureCalendar(
    Duration gap, {
    bool snapshot = false,
    Duration validity = const Duration(minutes: 2),
  }) {
    final frame = context();
    frame['calendar']['issued_at'] = now.add(gap).toIso8601String();
    frame['calendar']['valid_until'] = now
        .add(gap + validity)
        .toIso8601String();
    final normal = respond;
    respond = (a, p) async {
      final r = await normal(a, p);
      if (snapshot) {
        r['body']['context'] = frame;
      } else {
        r['body'] = frame;
      }
      return r;
    };
  }

  test(
    'ordinary gateway still rejects a 1us future-issued calendar without opt-in',
    () async {
      futureCalendar(const Duration(microseconds: 1));
      await expectLater(
        gateway.context(source.scope!),
        throwsA(isA<ProgressSdkFailure>()),
      );
      expect(requests.length, 1);
    },
  );

  test('issue-wait injection is restricted to literal HTTP loopback', () {
    for (final url in ['https://127.0.0.1', 'https://synthetic.invalid']) {
      for (final enableWait in [false, true]) {
        expect(
          () => SupabaseProgressGateway.forTesting(
            config: SupabaseConfig(
              url: url,
              publishableKey: 'sb_publishable_SYNTHETIC',
            ),
            source: source,
            waitForIssuedTime: enableWait,
            issueWait: (_) async {},
          ),
          throwsA(isA<ProgressSdkFailure>()),
        );
      }
    }
    expect(requests, isEmpty);
  });

  test(
    'M5 natural wait is restricted to the Android DEV origin and read flags',
    () {
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      bool enabled(String origin) {
        final instance = SupabaseProgressGateway(
          config: SupabaseConfig(
            url: origin,
            publishableKey: 'sb_publishable_synthetic_test_value_1234567890',
          ),
          source: source,
        );
        addTearDown(instance.dispose);
        expect(instance.policy.writes, isFalse);
        expect(instance.policy.native, isFalse);
        return instance.naturalWaitEnabled;
      }

      expect(
        enabled(progressMediaOrigin),
        const bool.fromEnvironment('NOURA_REVIEW_FULL_READ_V1') &&
            const bool.fromEnvironment('NOURA_M5_WAIT_FOR_ISSUE'),
      );
      expect(enabled('https://unrelated.invalid'), isFalse);
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(enabled(progressMediaOrigin), isFalse);
    },
  );

  test(
    'M5 half second lag preserves strict receipt and single snapshot read',
    () async {
      const gap = Duration(milliseconds: 510);
      final issued = now.add(gap);
      var waits = 0;
      bindIssueWait((d) async {
        expect(d, gap);
        waits++;
        now = now.add(d);
      });
      futureCalendar(gap, snapshot: true);
      final calendar = (await gateway.read(source.scope!, range)).calendar!;
      expect(calendar.observedAtUtc, issued);
      expect(
        calendar.expiresAtUtc.isAfter(issued.add(const Duration(minutes: 2))),
        isFalse,
      );
      expect(waits, 1);
      expect(requests.length, 1);
    },
  );

  for (final snapshot in [false, true]) {
    test(
      'opt-in waits for natural issue boundary, retains strict deadline and one request; snapshot=$snapshot',
      () async {
        const gap = Duration(microseconds: 184662);
        final issued = now.add(gap);
        final until = issued.add(const Duration(minutes: 2));
        var waits = 0;
        bindIssueWait((d) async {
          expect(d, gap);
          waits++;
          now = now.add(d);
        });
        futureCalendar(gap, snapshot: snapshot);
        final calendar = snapshot
            ? (await gateway.read(source.scope!, range)).calendar
            : await gateway.context(source.scope!);
        expect(calendar!.observedAtUtc, issued);
        expect(calendar.expiresAtUtc.isAfter(until), isFalse);
        expect(waits, 1);
        expect(requests.length, 1);
      },
    );
  }

  test(
    'future beyond bounded wait cap rejects without sleeping or a retry',
    () async {
      var waits = 0;
      bindIssueWait((_) async {
        waits++;
      });
      futureCalendar(
        SupabaseProgressGateway.maxNaturalIssueWait +
            const Duration(microseconds: 1),
      );
      await expectLater(
        gateway.context(source.scope!),
        throwsA(isA<ProgressSdkFailure>()),
      );
      expect(waits, 0);
      expect(requests.length, 1);
    },
  );

  test('waiting never accepts a stopped or backwards clock', () async {
    for (final backwards in [false, true]) {
      respond = (a, p) => {
        'protocol': 'noura-progress-api-v1',
        'action': a,
        'owner_id': sdkOwner,
        'request_nonce': p['p_request_nonce'],
        'body': context(),
      };
      bindIssueWait((_) async {
        if (backwards) now = now.subtract(const Duration(seconds: 1));
      });
      futureCalendar(const Duration(milliseconds: 185));
      await expectLater(
        gateway.context(source.scope!),
        throwsA(isA<ProgressSdkFailure>()),
      );
    }
    expect(requests.length, 2);
  });

  test(
    'session replacement while waiting cannot publish old calendar',
    () async {
      bindIssueWait((_) async {
        await install(sdkOther, sdk.sidB);
      });
      futureCalendar(const Duration(milliseconds: 185));
      final scope = source.scope!;
      await expectLater(
        gateway.context(scope),
        throwsA(isA<ProgressSdkFailure>()),
      );
      expect(requests.length, 1);
    },
  );

  test('oversleep cannot extend absolute calendar expiry', () async {
    bindIssueWait((_) async {
      now = now.add(const Duration(seconds: 3));
    });
    futureCalendar(
      const Duration(milliseconds: 185),
      validity: const Duration(seconds: 1),
    );
    await expectLater(
      gateway.context(source.scope!),
      throwsA(isA<ProgressSdkFailure>()),
    );
    expect(requests.length, 1);
  });

  test(
    'wait time consumes monotonic budget even if wall clock advances only to issue',
    () async {
      bindIssueWait((d) async {
        await Future<void>.delayed(const Duration(milliseconds: 40));
        now = now.add(d);
      });
      futureCalendar(
        const Duration(milliseconds: 5),
        validity: const Duration(milliseconds: 10),
      );
      await expectLater(
        gateway.context(source.scope!),
        throwsA(isA<ProgressSdkFailure>()),
      );
      expect(requests.length, 1);
    },
  );

  test(
    'candidate preview waits naturally then still needs explicit execute',
    () async {
      const gap = Duration(milliseconds: 185);
      final issued = now.add(gap);
      final normal = respond;
      respond = (a, p) async {
        final r = await normal(a, p);
        r['body']['issued_at'] = issued.toIso8601String();
        r['body']['expires_at'] = issued
            .add(const Duration(minutes: 2))
            .toIso8601String();
        return r;
      };
      bindIssueWait((d) async {
        now = now.add(d);
      });
      final scope = source.scope!, command = sdkCommand();
      final proof =
          await gateway.preview(scope, command) as ProgressServerPreview;
      expect(now.isBefore(proof.issuedAt), isFalse);
      gateway.validatePreview(scope, command, proof);
      expect(requests.length, 1);
      expect(requests.single.containsKey('p_confirmation'), isFalse);
    },
  );
  test(
    'read authenticates captured token, sends only range and nonce, preserves scope',
    () async {
      final scope = source.scope!;
      final r = await gateway.read(scope, range);
      expect(identical(r.scope, scope), true);
      expect(r.snapshot.metrics.single.weight!.decimal, '70.00');
      expect(requests.single.keys.toSet(), {
        'p_from',
        'p_to',
        'p_request_nonce',
      });
      expect(
        tokens.single,
        'Bearer ${client.auth.currentSession!.accessToken}',
      );
      expect(r.calendar!.timezone, 'UTC');
    },
  );
  test('missing preference never invents timezone or calendar', () async {
    final normal = respond;
    respond = (a, p) async {
      final r = await normal(a, p);
      r['body'] = {'timezone': null, 'preference_version': 0, 'calendar': null};
      return r;
    };
    expect(await gateway.context(source.scope!), null);
  });
  for (final field in ['owner_id', 'request_nonce', 'action', 'protocol']) {
    test('read rejects response binding mismatch $field', () async {
      final normal = respond;
      respond = (a, p) async {
        final r = await normal(a, p);
        r[field] = 'wrong';
        return r;
      };
      await expectLater(
        gateway.read(source.scope!, range),
        throwsA(isA<ProgressSdkFailure>()),
      );
    });
  }
  test(
    'read rejects another owner inside a row and unknown snapshot fields',
    () async {
      final normal = respond;
      respond = (a, p) async {
        final r = await normal(a, p);
        r['body']['snapshot']['metrics'] = [sdkTarget(owner: sdkOther)];
        return r;
      };
      await expectLater(
        gateway.read(source.scope!, range),
        throwsA(isA<ProgressSdkFailure>()),
      );
      respond = (a, p) async {
        final r = await normal(a, p);
        r['body']['snapshot']['truncated'] = true;
        return r;
      };
      await expectLater(
        gateway.read(source.scope!, range),
        throwsA(isA<ProgressSdkFailure>()),
      );
    },
  );
  test('unchanged revision still requires a fresh calendar', () async {
    final first = await gateway.read(source.scope!, range);
    final normal = respond;
    respond = (a, p) async {
      final r = await normal(a, p);
      r['body']['context']['calendar']['valid_until'] = now
          .subtract(const Duration(seconds: 1))
          .toIso8601String();
      return r;
    };
    expect(first.snapshot.revision, 'a' * 64);
    await expectLater(
      gateway.read(source.scope!, range),
      throwsA(isA<ProgressSdkFailure>()),
    );
  });
  for (final sameOwner in [false, true]) {
    test(
      'stale read cannot publish after same-controller session replacement $sameOwner',
      () async {
        final entered = Completer<void>(), release = Completer<void>();
        final normal = respond;
        respond = (a, p) async {
          entered.complete();
          await release.future;
          return normal(a, p);
        };
        final old = source.scope!, future = gateway.read(source.scope!, range);
        final assertion = expectLater(
          future,
          throwsA(isA<ProgressSdkFailure>()),
        );
        await entered.future;
        await install(sameOwner ? sdkOwner : sdkOther, sdk.sidB);
        release.complete();
        await assertion;
        expect(old.isCurrent(), false);
        expect(identical(source.scope, old), false);
      },
    );
  }
  test(
    'refresh keeps scope but never swaps credential of in-flight RPC',
    () async {
      final entered = Completer<void>(), release = Completer<void>();
      final normal = respond;
      respond = (a, p) async {
        entered.complete();
        await release.future;
        return normal(a, p);
      };
      final scope = source.scope!,
          oldToken = client.auth.currentSession!.accessToken;
      final pending = gateway.read(scope, range);
      await entered.future;
      await install(sdkOwner, sdk.sidA, revision: 1);
      release.complete();
      await pending;
      expect(identical(source.scope, scope), true);
      expect(tokens.single, 'Bearer $oldToken');
    },
  );
  test('preview and execute require captured proof and exact target', () async {
    final command = sdkCommand(), scope = source.scope!;
    final p = await gateway.preview(scope, command) as ProgressServerPreview;
    final result = await gateway.execute(scope, command, p);
    expect(result.outcome, ProgressOutcome.applied);
    expect(requests.last['p_confirmation'], {
      'preview_id': sdkPreviewId,
      'secret': sdkSecret,
    });
  });
  test(
    'ordinary configuration hard-gates preview and execute with zero dispatches',
    () async {
      gateway.dispose();
      gateway = SupabaseProgressGateway.forTesting(
        config: config,
        source: source,
      );
      await expectLater(
        gateway.preview(source.scope!, sdkCommand()),
        throwsA(isA<ProgressSdkFailure>()),
      );
      await expectLater(
        gateway.execute(source.scope!, sdkCommand(), sdkPreview()),
        throwsA(isA<ProgressSdkFailure>()),
      );
      expect(requests, isEmpty);
      expect(progressWritesEnabled, false);
    },
  );
  test('test mutation hook refuses remote HTTPS and secret key configs', () {
    expect(
      () => SupabaseProgressGateway.forTesting(
        config: const SupabaseConfig(
          url: 'https://example.com',
          publishableKey: 'sb_publishable_synthetic',
        ),
        source: source,
        allowLoopbackMutations: true,
      ),
      throwsA(isA<ProgressSdkFailure>()),
    );
    expect(
      () => SupabaseProgressGateway(
        config: const SupabaseConfig(
          url: 'https://example.com',
          publishableKey: 'sb_secret_forbidden',
        ),
        source: source,
      ),
      throwsA(isA<ProgressSdkFailure>()),
    );
  });
  test(
    'forged preview, old session proof and expired proof never dispatch execute',
    () async {
      final scope = source.scope!, command = sdkCommand();
      await expectLater(
        gateway.execute(scope, command, sdkPreview()),
        throwsA(isA<ProgressSdkFailure>()),
      );
      final p = await gateway.preview(scope, command) as ProgressServerPreview;
      now = now.add(const Duration(minutes: 3));
      await expectLater(
        gateway.execute(scope, command, p),
        throwsA(isA<ProgressSdkFailure>()),
      );
      now = now.subtract(const Duration(minutes: 3));
      await expectLater(
        gateway.execute(scope, command, p),
        throwsA(isA<ProgressSdkFailure>()),
      );
      expect(requests.length, 1);
    },
  );
  test('same-owner new session cannot execute an old preview', () async {
    final c = sdkCommand(), old = source.scope!;
    final p = await gateway.preview(old, c) as ProgressServerPreview;
    await install(sdkOwner, sdk.sidB);
    await expectLater(
      gateway.execute(source.scope!, c, p),
      throwsA(isA<ProgressSdkFailure>()),
    );
    expect(requests.length, 1);
  });
  test(
    'lookup stays read-only and not_found is not a no-write verdict',
    () async {
      final r = await gateway.lookup(source.scope!, sdkCommand());
      expect(r.outcome, ProgressOutcome.notFound);
      expect(requests.single.containsKey('p_confirmation'), false);
    },
  );
  test('changed command echo and wrong saved target fail closed', () async {
    final normal = respond;
    respond = (a, p) async {
      final r = await normal(a, p);
      r['canonical_envelope'] = 'changed';
      return r;
    };
    await expectLater(
      gateway.lookup(source.scope!, sdkCommand()),
      throwsA(isA<ProgressSdkFailure>()),
    );
    respond = (a, p) async {
      final r = await normal(a, p);
      r['body'] = {
        'outcome': 'applied',
        'replayed': true,
        'saved': sdkTarget(weight: '71.00'),
      };
      return r;
    };
    await expectLater(
      gateway.lookup(source.scope!, sdkCommand()),
      throwsA(isA<ProgressSdkFailure>()),
    );
  });
  test('server errors are redacted and never automatically retried', () async {
    respond = (a, p) => throw StateError('synthetic private exception');
    Object? failure;
    try {
      await gateway.lookup(source.scope!, sdkCommand());
    } catch (e) {
      failure = e;
    }
    expect(failure, isA<ProgressSdkFailure>());
    expect(failure.toString(), isNot(contains('private exception')));
    expect(requests.length, 1);
  });
  test(
    'lookup remains available with the ordinary closed mutation gate',
    () async {
      gateway.dispose();
      gateway = SupabaseProgressGateway.forTesting(
        config: config,
        source: source,
      );
      expect(
        (await gateway.lookup(source.scope!, sdkCommand())).outcome,
        ProgressOutcome.notFound,
      );
      expect(requests.single.containsKey('p_confirmation'), false);
    },
  );
  for (final outcome in ['unknown', 'rejected']) {
    test('typed $outcome is decoded without becoming applied', () async {
      final normal = respond;
      respond = (a, p) async {
        final r = await normal(a, p);
        r['body'] = {
          'outcome': outcome,
          'known_not_applied': outcome == 'rejected',
          if (outcome == 'rejected') 'stale': true,
        };
        return r;
      };
      final result = await gateway.lookup(source.scope!, sdkCommand());
      expect(
        result.outcome,
        outcome == 'rejected'
            ? ProgressOutcome.rejected
            : ProgressOutcome.unknown,
      );
      expect(result.saved, null);
    });
  }
  test(
    'lookup rejects false receipt replay and false not-applied claim',
    () async {
      final normal = respond;
      respond = (a, p) async {
        final r = await normal(a, p);
        r['body'] = {
          'outcome': 'applied',
          'replayed': false,
          'saved': sdkTarget(),
        };
        return r;
      };
      await expectLater(
        gateway.lookup(source.scope!, sdkCommand()),
        throwsA(isA<ProgressSdkFailure>()),
      );
      respond = (a, p) async {
        final r = await normal(a, p);
        r['body'] = {'outcome': 'not_found', 'known_not_applied': true};
        return r;
      };
      await expectLater(
        gateway.lookup(source.scope!, sdkCommand()),
        throwsA(isA<ProgressSdkFailure>()),
      );
    },
  );
  test('request timeout is ambiguous and does not retry', () async {
    gateway.dispose();
    gateway = SupabaseProgressGateway.forTesting(
      config: config,
      source: source,
      timeout: const Duration(milliseconds: 150),
    );
    final entered = Completer<void>(), release = Completer<void>();
    final normal = respond;
    respond = (a, p) async {
      entered.complete();
      await release.future;
      return normal(a, p);
    };
    final assertion = expectLater(
      gateway.lookup(source.scope!, sdkCommand()),
      throwsA(isA<ProgressSdkFailure>()),
    );
    await entered.future;
    await assertion;
    release.complete();
    expect(requests.length, 1);
  });
  test('disposed gateway and invalidated scope dispatch nothing', () async {
    final scope = source.scope!;
    gateway.dispose();
    await expectLater(
      gateway.read(scope, range),
      throwsA(isA<ProgressSdkFailure>()),
    );
    expect(requests, isEmpty);
  });
}
