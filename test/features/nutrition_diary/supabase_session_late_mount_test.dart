import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/data/supabase_authentication_gateway.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/nutrition_diary/application/nutrition_add_controller.dart';
import 'package:noura/features/nutrition_diary/application/nutrition_diary_controller.dart';
import 'package:noura/features/nutrition_diary/data/nutrition_diary_reader.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'nutrition_add_controller_test.dart' show AddGateway;
import 'nutrition_diary_controller_test.dart' show ControlledDiarySource;

Future<void> settleSessions() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 3));
  }
}

void main() {
  late HttpServer server;
  late SupabaseClient client;
  late SupabaseAuthenticationGateway gateway;
  late ProviderContainer container;
  Completer<void>? holdProfile;

  Future<void> session(String owner) => client.auth.setInitialSession(
    jsonEncode({
      'access_token': 'synthetic-test-$owner',
      'token_type': 'bearer',
      'user': {'id': owner},
    }),
  );
  setUp(() async {
    holdProfile = null;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      expect(request.uri.path, '/rest/v1/profiles');
      final wait = holdProfile;
      if (wait != null) await wait.future;
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode([
          {
            'onboarding_completed_at': '2026-11-29T00:00:00Z',
            'nickname': 'Test user',
          },
        ]),
      );
      await request.response.close();
    });
    client = SupabaseClient(
      'http://127.0.0.1:${server.port}',
      'synthetic-test-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    await session('owner-a');
    gateway = SupabaseAuthenticationGateway(client);
    container = ProviderContainer(
      overrides: [
        authenticationGatewayProvider.overrideWithValue(gateway),
        nutritionFoodGatewayProvider.overrideWithValue(AddGateway()),
        nutritionDiarySourceProvider.overrideWithValue(
          () => ControlledDiarySource(
            (_) => const NutritionDiaryPage(rows: [], isComplete: true),
          ),
        ),
      ],
    );
  });
  tearDown(() async {
    if (holdProfile != null && !holdProfile!.isCompleted) {
      holdProfile!.complete();
    }
    container.dispose();
    await client.dispose();
    await server.close(force: true);
  });

  test(
    'SDK late feature mount does not replay already-resolved login and lock forever',
    () async {
      container.listen(authControllerProvider, (_, next) {});
      await settleSessions();
      expect(
        container.read(authControllerProvider).session.status,
        AuthStatus.signedInComplete,
      );
      container.listen(nutritionDiaryControllerProvider, (_, next) {});
      container.listen(nutritionAddControllerProvider, (_, next) {});
      await settleSessions();
      expect(
        container.read(nutritionDiaryControllerProvider).phase,
        NutritionDiaryPhase.ready,
      );
      expect(
        container.read(nutritionAddControllerProvider).phase,
        NutritionAddPhase.results,
      );
    },
  );
  test(
    'bootstrap resubscription does not permanently cancel future SDK events',
    () async {
      container.listen(authControllerProvider, (_, next) {});
      await settleSessions();
      await container.read(authControllerProvider.notifier).retryBootstrap();
      await session('owner-b');
      await settleSessions();
      expect(container.read(authControllerProvider).session.userId, 'owner-b');
      container.listen(nutritionDiaryControllerProvider, (_, next) {});
      await settleSessions();
      expect(
        container.read(nutritionDiaryControllerProvider).phase,
        NutritionDiaryPhase.ready,
      );
    },
  );

  test(
    'future SDK switch/refresh still clears both features until profile resolves',
    () async {
      container.listen(authControllerProvider, (_, next) {});
      await settleSessions();
      container.listen(nutritionDiaryControllerProvider, (_, next) {});
      container.listen(nutritionAddControllerProvider, (_, next) {});
      await settleSessions();
      holdProfile = Completer<void>();
      await session('owner-b');
      await settleSessions();
      expect(
        container.read(nutritionDiaryControllerProvider).phase,
        NutritionDiaryPhase.locked,
      );
      expect(
        container.read(nutritionAddControllerProvider).phase,
        NutritionAddPhase.locked,
      );
      holdProfile!.complete();
      holdProfile = null;
      await settleSessions();
      expect(container.read(authControllerProvider).session.userId, 'owner-b');
      expect(
        container.read(nutritionDiaryControllerProvider).phase,
        NutritionDiaryPhase.ready,
      );
      expect(
        container.read(nutritionAddControllerProvider).phase,
        NutritionAddPhase.results,
      );
      await session('owner-b');
      await settleSessions();
      expect(
        container.read(nutritionDiaryControllerProvider).phase,
        NutritionDiaryPhase.ready,
      );
    },
  );
}
