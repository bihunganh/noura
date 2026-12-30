import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noura/features/progress/data/progress_candidate_http.dart';
import 'package:noura/features/progress/application/progress_runtime_policy.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const origin = 'http://127.0.0.1:19999';
  const path =
      '00000000-0000-0000-0000-000000000001/00000000-0000-0000-0000-000000000002.jpg';

  test(
    'candidate budget cannot be constructed while account startup is closed',
    () {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        expect(ProgressCandidateRequestBudget.forCandidate, throwsStateError);
        expect(
          () => ProgressCandidateRequestBudget.forSyntheticTests(
            origin: progressMediaOrigin,
            elapsed: () => Duration.zero,
          ),
          throwsStateError,
        );
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  test(
    'shared SDK/RPC/Storage clients consume one counter; closing one does not reset it',
    () async {
      final budget = ProgressCandidateRequestBudget.forSyntheticTests(
        origin: origin,
        elapsed: () => Duration.zero,
      );
      var requests = 0;
      http.Client next() => budget.wrap(
        MockClient((r) async {
          requests++;
          expect(r.followRedirects, isFalse);
          expect(r.headers.containsKey('cookie'), isFalse);
          expect(r.headers['cache-control'], 'no-store');
          return http.Response('{}', 200);
        }),
      );
      final sdk = next(), rpc = next(), storage = next();
      await sdk.get(
        Uri.parse(
          '$origin/rest/v1/profiles?select=onboarding_completed_at,nickname',
        ),
      );
      sdk.close();
      await rpc.post(Uri.parse('$origin/rest/v1/rpc/read_progress_snapshot'));
      await storage.get(
        Uri.parse('$origin/storage/v1/object/progress-private/$path'),
      );
      expect(budget.forwarded, 3);
      expect(requests, 3);
      rpc.close();
      storage.close();
    },
  );

  test('budget admits only fixed Edge POST without URL options', () async {
    final budget = ProgressCandidateRequestBudget.forSyntheticTests(
      origin: origin,
      elapsed: () => Duration.zero,
    );
    var calls = 0;
    final client = budget.wrap(
      MockClient((_) async {
        calls++;
        return http.Response('{}', 200);
      }),
    );
    addTearDown(client.close);
    final url = '$origin/functions/v1/noura-progress-photo-read';
    await client.post(Uri.parse(url));
    expect(calls, 1);
    await expectLater(client.get(Uri.parse(url)), throwsStateError);
    expect(calls, 1);
    // A rejected request halts this budget; each malformed route gets a fresh one.
    for (final suffix in ['?token=synthetic', '/other', 'x']) {
      final b = ProgressCandidateRequestBudget.forSyntheticTests(
        origin: origin,
        elapsed: () => Duration.zero,
      );
      final c = b.wrap(
        MockClient((_) async {
          calls++;
          return http.Response('{}', 200);
        }),
      );
      await expectLater(c.post(Uri.parse(url + suffix)), throwsStateError);
      expect(b.forwarded, 0);
      c.close();
    }
    expect(calls, 1);
  });

  test(
    '117 work requests leave 3 reserved local signouts and never permit request121',
    () async {
      final budget = ProgressCandidateRequestBudget.forSyntheticTests(
        origin: origin,
        elapsed: () => Duration.zero,
      );
      var calls = 0;
      final client = budget.wrap(
        MockClient((_) async {
          calls++;
          return http.Response('{}', 200);
        }),
      );
      addTearDown(client.close);
      final work = Uri.parse('$origin/rest/v1/rpc/read_progress_context');
      for (var i = 0; i < 117; i++) {
        await client.post(work);
      }
      await expectLater(client.post(work), throwsStateError);
      final logout = Uri.parse('$origin/auth/v1/logout?scope=local');
      for (var i = 0; i < 3; i++) {
        await client.post(logout);
      }
      await expectLater(client.post(logout), throwsStateError);
      expect(calls, 120);
      expect(budget.forwarded, 120);
      expect(budget.logouts, 3);
    },
  );

  test(
    'expiry stops new work, preserves cleanup and accepts an already-dispatched ACK',
    () async {
      var elapsed = Duration.zero;
      final budget = ProgressCandidateRequestBudget.forSyntheticTests(
        origin: origin,
        elapsed: () => elapsed,
      );
      final started = Completer<void>(), done = Completer<void>();
      final client = budget.wrap(
        MockClient((r) async {
          if (r.url.path.contains('/rpc/')) {
            started.complete();
            await done.future;
          }
          return http.Response('{}', 200);
        }),
      );
      addTearDown(client.close);
      final first = client.post(
        Uri.parse('$origin/rest/v1/rpc/execute_progress_mutation'),
      );
      await started.future;
      elapsed = const Duration(minutes: 45);
      done.complete();
      expect((await first).statusCode, 200);
      await expectLater(
        client.post(Uri.parse('$origin/rest/v1/rpc/lookup_progress_receipt')),
        throwsStateError,
      );
      expect(
        (await client.post(
          Uri.parse('$origin/auth/v1/logout?scope=local'),
        )).statusCode,
        200,
      );
      expect(budget.forwarded, 2);
    },
  );

  test(
    'unexpected origin/Auth refresh/signup/global logout/query stops work before forwarding',
    () async {
      for (final url in [
        'https://synthetic.invalid/rest/v1/rpc/read_progress_context',
        '$origin/auth/v1/token?grant_type=refresh_token',
        '$origin/auth/v1/signup',
        '$origin/auth/v1/logout?scope=global',
        '$origin/auth/v1/token?grant_type=password&extra=x',
        '$origin/rest/v1/rpc/execute_workout_mutation',
        '$origin/rest/v1/rpc/read_progress_context?q=x',
      ]) {
        final budget = ProgressCandidateRequestBudget.forSyntheticTests(
          origin: origin,
          elapsed: () => Duration.zero,
        );
        var calls = 0;
        final client = budget.wrap(
          MockClient((_) async {
            calls++;
            return http.Response('{}', 200);
          }),
        );
        await expectLater(client.post(Uri.parse(url)), throwsStateError);
        await expectLater(
          client.post(Uri.parse('$origin/rest/v1/rpc/read_progress_context')),
          throwsStateError,
        );
        expect(calls, 0);
        await client.post(Uri.parse('$origin/auth/v1/logout?scope=local'));
        expect(calls, 1);
        client.close();
      }
    },
  );

  test(
    'negative Storage routes require separate QA opt-in; no global mutable bypass',
    () async {
      for (final enabled in [false, true]) {
        final budget = ProgressCandidateRequestBudget.forSyntheticTests(
          origin: origin,
          elapsed: () => Duration.zero,
          qaProbes: enabled,
        );
        var calls = 0;
        final client = budget.wrap(
          MockClient((_) async {
            calls++;
            return http.Response('{}', 200);
          }),
        );
        final sign = client.post(
          Uri.parse('$origin/storage/v1/object/sign/progress-private/$path'),
        );
        if (enabled) {
          await sign;
          expect(calls, 1);
        } else {
          await expectLater(sign, throwsStateError);
          expect(calls, 0);
        }
        client.close();
      }
    },
  );

  test('response cookies are discarded and redirects remain blocked', () async {
    final budget = ProgressCandidateRequestBudget.forSyntheticTests(
      origin: origin,
      elapsed: () => Duration.zero,
    );
    var calls = 0;
    final client = budget.wrap(
      MockClient((request) async {
        calls++;
        expect(request.headers.containsKey('cookie'), isFalse);
        return http.Response(
          '{}',
          200,
          headers: calls == 1
              ? {
                  'set-cookie': 'synthetic=discard',
                  'content-type': 'application/json',
                }
              : {'location': 'https://example.invalid/'},
        );
      }),
    );
    final url = Uri.parse('$origin/auth/v1/token?grant_type=password');
    try {
      final response = await client.post(
        url,
        headers: {'cookie': 'discard=also'},
      );
      expect(response.headers.containsKey('set-cookie'), isFalse);
      expect(response.headers['content-type'], 'application/json');
      expect(response.body, '{}');
      await expectLater(client.post(url), throwsStateError);
      expect(calls, 2);
    } finally {
      client.close();
    }
  });

  test('authenticated object path admits reads and denies uploads', () async {
    final budget = ProgressCandidateRequestBudget.forSyntheticTests(
      origin: origin,
      elapsed: () => Duration.zero,
    );
    var calls = 0;
    final client = budget.wrap(
      MockClient((_) async {
        calls++;
        return http.Response.bytes([255, 216, 255, 217], 200);
      }),
    );
    final url = Uri.parse(
      '$origin/storage/v1/object/authenticated/progress-private/$path',
    );
    try {
      expect((await client.get(url)).statusCode, 200);
      await expectLater(
        client.post(url, headers: {'x-upsert': 'false'}),
        throwsStateError,
      );
      expect(calls, 1);
      expect(budget.forwarded, 1);
    } finally {
      client.close();
    }
  });

  test('failed Auth stops new login, but cleanup remains available', () async {
    final budget = ProgressCandidateRequestBudget.forSyntheticTests(
      origin: origin,
      elapsed: () => Duration.zero,
    );
    var calls = 0;
    final client = budget.wrap(
      MockClient((_) async {
        calls++;
        return http.Response('{}', 400);
      }),
    );
    await client.post(Uri.parse('$origin/auth/v1/token?grant_type=password'));
    await expectLater(
      client.post(Uri.parse('$origin/auth/v1/token?grant_type=password')),
      throwsStateError,
    );
    await client.post(Uri.parse('$origin/auth/v1/logout?scope=local'));
    expect(calls, 2);
    client.close();
  });

  test(
    'locked SDK metadata 503 is one attempt, not an automatic mutation replay',
    () async {
      final budget = ProgressCandidateRequestBudget.forSyntheticTests(
        origin: origin,
        elapsed: () => Duration.zero,
      );
      var calls = 0;
      final transport = budget.wrap(
        MockClient((request) async {
          calls++;
          return http.Response(
            '{"message":"synthetic unknown ACK","code":"PGRST000"}',
            503,
            request: request,
          );
        }),
      );
      final sdk = SupabaseClient(
        origin,
        'sb_publishable_SYNTHETIC',
        httpClient: transport,
        postgrestOptions: progressCandidatePostgrestOptions,
        accessToken: () async => 'synthetic',
      );
      try {
        await expectLater(
          sdk
              .schema('noura_progress_api')
              .rpc('sdk_photo_begin', params: {'p_photo': 'synthetic'}),
          throwsA(isA<PostgrestException>()),
        );
        expect(calls, 1);
        expect(budget.forwarded, 1);
        expect(budget.workStopped, isFalse);
      } finally {
        await sdk.dispose();
        transport.close();
      }
    },
  );

  test(
    'real locked SDK accepts password login with response cookies within shared budget',
    () async {
      const owner = '00000000-0000-0000-0000-000000000001';
      final budget = ProgressCandidateRequestBudget.forSyntheticTests(
        origin: origin,
        elapsed: () => Duration.zero,
      );
      final transport = budget.wrap(
        MockClient((request) async {
          expect(request.headers.containsKey('cookie'), isFalse);
          if (request.url.path == '/auth/v1/token') {
            return http.Response(
              jsonEncode({
                'access_token': 'synthetic.token.signature',
                'refresh_token': 'synthetic-refresh',
                'token_type': 'bearer',
                'expires_in': 3600,
                'user': {
                  'id': owner,
                  'aud': 'authenticated',
                  'role': 'authenticated',
                  'app_metadata': {},
                  'user_metadata': {},
                  'created_at': '2026-12-10T00:00:00Z',
                },
              }),
              200,
              headers: {'set-cookie': 'synthetic=discard; Secure; HttpOnly'},
            );
          }
          if (request.url.path == '/rest/v1/profiles') {
            return http.Response('[]', 200);
          }
          return http.Response('', 204);
        }),
      );
      final sdk = SupabaseClient(
        origin,
        'sb_publishable_SYNTHETIC',
        httpClient: transport,
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      try {
        await sdk.auth.signInWithPassword(
          email: 'synthetic@example.invalid',
          password: 'synthetic-only',
        );
        await sdk
            .from('profiles')
            .select('onboarding_completed_at,nickname')
            .maybeSingle();
        await sdk.auth.signOut(scope: SignOutScope.local);
        expect(budget.forwarded, 3);
        expect(budget.logins, 1);
        expect(budget.logouts, 1);
      } finally {
        await sdk.dispose();
        transport.close();
      }
    },
  );
}
