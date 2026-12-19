import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noura/core/config/supabase_config.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/workout/application/workout_host_providers.dart';
import 'package:noura/features/workout/data/supabase_workout_session_source.dart';
import 'package:noura/features/workout/planner/binding.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'supabase_workout_session_source_test.dart' as sdk;

class _Auth extends AuthController {
  @override
  AuthViewState build() => const AuthViewState(
    session: AuthSessionState(status: AuthStatus.signedInComplete, userId: 'A'),
  );

  void update(String? owner, {String? nickname}) {
    state = AuthViewState(
      session: AuthSessionState(
        status: owner == null
            ? AuthStatus.signedOut
            : AuthStatus.signedInComplete,
        userId: owner,
        nickname: nickname,
      ),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('noura/m6/training');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late SupabaseClient client;
  late SupabaseWorkoutSessionSource source;
  late ProviderContainer container;
  late _Auth auth;
  late int clears;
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

  setUp(() async {
    clears = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'clear') clears++;
      return true;
    });
    const config = SupabaseConfig(
      url: 'https://synthetic.invalid',
      publishableKey: 'sb_publishable_synthetic',
    );
    client = SupabaseClient(
      config.url,
      'synthetic',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((_) async => http.Response('[]', 200)),
    );
    await install('A', sdk.sidA);
    source = SupabaseWorkoutSessionSource(client);
    await sdk.drain();
    auth = _Auth();
    container = ProviderContainer(
      overrides: [
        authControllerProvider.overrideWith(() => auth),
        supabaseClientProvider.overrideWithValue(client),
        workoutSdkSessionSourceProvider.overrideWithValue(source),
        workoutManualWriteEnabledProvider.overrideWithValue(true),
        workoutRuntimeConfigProvider.overrideWithValue(config),
      ],
    );
    container.listen(planBookProvider, (_, _) {});
    expect(container.read(planBookProvider)!.active, isTrue);
    await sdk.drain();
    expect(clears, 0);
  });
  tearDown(() async {
    container.dispose();
    source.dispose();
    await client.dispose();
    messenger.setMockMethodCallHandler(channel, null);
  });

  for (final refresh in [false, true]) {
    test(
      refresh
          ? 'same SDK session refresh preserves plan and alarms'
          : 'nickname update preserves plan and alarms',
      () async {
        final book = container.read(planBookProvider)!;
        final identity = source.identity;
        if (refresh) await install('A', sdk.sidA, revision: 1);
        auth.update('A', nickname: refresh ? null : 'Updated');
        final current = container.read(planBookProvider);
        await sdk.drain();
        expect(source.identity, same(identity));
        expect(
          clears,
          0,
          reason: 'same owner and SDK identity must not clear reminders',
        );
        expect(current, same(book));
        expect(book.active, isTrue);
      },
    );
  }

  test(
    'owner switch blocks mismatched SDK and clears previous alarms',
    () async {
      final a = container.read(planBookProvider)!;
      auth.update('B');
      expect(container.read(planBookProvider), isNull);
      await sdk.drain();
      expect(a.active, isFalse);
      expect(clears, 1);
      await install('B', sdk.sidB);
      expect(container.read(planBookProvider)!.ownerId, 'B');
    },
  );

  test('logout revokes the book and clears alarms', () async {
    final a = container.read(planBookProvider)!;
    auth.update(null);
    expect(container.read(planBookProvider), isNull);
    await sdk.drain();
    expect(a.active, isFalse);
    expect(clears, 1);
  });

  test('new SDK identity for same owner revokes previous book', () async {
    final a = container.read(planBookProvider)!;
    await install('A', sdk.sidB);
    final current = container.read(planBookProvider);
    expect(current, isNot(same(a)));
    expect(a.active, isFalse);
    expect(clears, 1);
  });
}
