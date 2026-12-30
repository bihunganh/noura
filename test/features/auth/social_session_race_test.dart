import 'dart:async';

import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noura/core/config/supabase_config.dart';
import 'package:noura/features/auth/data/social_auth.dart';
import 'package:noura/features/auth/data/supabase_authentication_gateway.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Memory extends GotrueAsyncStorage {
  final map = <String, String>{};
  @override
  Future<String?> getItem({required String key}) async => map[key];
  @override
  Future<void> setItem({required String key, required String value}) async {
    map[key] = value;
  }

  @override
  Future<void> removeItem({required String key}) async {
    map.remove(key);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final provider in SocialAccount.values) {
    for (final scenario in [
      'callback first',
      'email first',
      'exchange rejected',
      'logout pending',
    ]) {
      test('G02 ${provider.name} $scenario', () async {
        final entered = Completer<void>();
        final release = Completer<void>();
        final calls = <String>[];
        final emailFirst = scenario == 'email first';
        final mock = MockClient((req) async {
          if (req.url.path.endsWith('/logout')) {
            calls.add('logout');
            return http.Response('', 204);
          }
          expect(req.url.path, '/auth/v1/token');
          final grant = req.url.queryParameters['grant_type']!;
          expect(grant, anyOf('pkce', 'password'));
          calls.add(grant);
          final social = grant == 'pkce';
          if (!entered.isCompleted) {
            entered.complete();
            await release.future;
          }
          if (social && scenario == 'exchange rejected') {
            return http.Response(
              '{"error":"invalid_grant","msg":"fixture"}',
              400,
              headers: {'content-type': 'application/json'},
            );
          }
          final id = social ? 'A' : 'B';
          return http.Response(
            jsonEncode({
              'access_token': 'fixture-$id',
              'token_type': 'bearer',
              'refresh_token': 'mock-$id',
              'expires_in': 3600,
              'user': {
                'id': id,
                'aud': 'authenticated',
                'created_at': '2026-12-01T00:00:00Z',
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        });
        const config = SupabaseConfig(
          url: 'https://unit.invalid',
          publishableKey: 'sb_publishable_fixture',
        );
        final instance = await Supabase.initialize(
          url: config.url,
          publishableKey: config.publishableKey,
          httpClient: mock,
          debug: false,
          authOptions: M6SocialAuth.options.copyWith(
            autoRefreshToken: false,
            detectSessionInUri: false,
            localStorage: const EmptyLocalStorage(),
            pkceAsyncStorage: _Memory(),
          ),
        );
        addTearDown(() async {
          if (!release.isCompleted) release.complete();
          await instance.dispose();
        });
        final auth = instance.client.auth;
        final gateway = SupabaseAuthenticationGateway(instance.client);
        final service = M6SocialAuth(config, instance.client);
        Future<AuthUserSession> loginB() =>
            gateway.signIn(email: 'b@example.invalid', password: 'fixture');
        await auth.getOAuthSignInUrl(
          provider: provider.provider,
          redirectTo: M6SocialAuth.redirect,
        );
        final callback = Uri.parse(
          '${M6SocialAuth.redirect}?code=fixture${provider == SocialAccount.facebook ? '#_=_' : ''}',
        );
        final gate = M6SocialAuth.options.detectSessionInUriPredicate!;
        void dispatch() => expect(gate(callback), isFalse);
        Future<void> flush() async {
          for (var i = 0; i < 8; i++) {
            await Future<void>.delayed(Duration.zero);
          }
        }

        expect(
          gate(Uri.parse('${M6SocialAuth.redirect}?code=a&code=b')),
          isFalse,
        );
        await flush();
        expect(calls, isEmpty);
        if (emailFirst) {
          final pending = loginB();
          await entered.future.timeout(const Duration(seconds: 3));
          dispatch();
          await flush();
          expect(calls, ['password']);
          release.complete();
          expect((await pending).userId, 'B');
          dispatch();
          await flush();
          expect(gateway.currentSession?.userId, 'B');
          expect(calls, ['password']);
          return;
        }
        dispatch();
        await entered.future.timeout(const Duration(seconds: 3));
        expect(calls, ['pkce']);
        dispatch();
        final blocked = throwsA(
          isA<AuthFailure>().having((e) => e.message, 'message', isNotEmpty),
        );
        await expectLater(loginB(), blocked);
        await expectLater(
          gateway.signUp(email: 'b@example.invalid', password: 'fixture'),
          blocked,
        );
        await expectLater(
          gateway.verifySignupOtp(email: 'b@example.invalid', token: '123456'),
          blocked,
        );
        await expectLater(service.open(provider), blocked);
        await flush();
        expect(calls, ['pkce']);
        expect(gateway.currentSession, isNull);
        if (scenario == 'logout pending') {
          var finished = false;
          final logout = gateway.signOut().then((_) {
            finished = true;
          });
          await flush();
          expect(finished, isFalse);
          await expectLater(loginB(), blocked);
          dispatch();
          release.complete();
          await logout.timeout(const Duration(seconds: 3));
          await flush();
          expect(gateway.currentSession, isNull);
          expect(auth.currentSession, isNull);
          expect(calls, ['pkce', 'logout']);
        } else {
          release.complete();
          await flush();
          if (scenario == 'callback first') {
            expect(gateway.currentSession?.userId, 'A');
            expect(calls, ['pkce']);
            await gateway.signOut();
          } else {
            expect(gateway.currentSession, isNull);
            expect(calls, ['pkce']);
          }
        }
        expect((await loginB()).userId, 'B');
        dispatch();
        await flush();
        expect(calls.where((v) => v == 'pkce'), hasLength(1));
        expect(gateway.currentSession?.userId, 'B');
      });
    }
  }
}
