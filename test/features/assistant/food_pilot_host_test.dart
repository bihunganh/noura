import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noura/main_m5_dev.dart' as pilot;
import 'package:noura/features/assistant/presentation/natural_input.dart';
import 'package:noura/features/assistant/application/intent_router.dart';
import 'package:noura/features/assistant/data/assistant_suggestion.dart';
import 'package:noura/features/assistant/data/voice_transcription.dart';
import 'package:noura/features/assistant/domain/assistant_intent.dart';
import 'package:noura/features/progress/application/progress_runtime_policy.dart';
import 'package:noura/features/progress/application/progress_submission_providers.dart';
import 'package:noura/features/workout/application/workout_host_providers.dart';
import 'package:noura/core/config/supabase_config.dart';
import 'package:noura/features/assistant/application/action_coordinator.dart';
import 'package:noura/features/assistant/application/food_action.dart';
import 'package:noura/features/assistant/data/diary_recovery.dart';
import 'package:noura/features/assistant/data/food_preview_gateway.dart';
import 'package:noura/features/assistant/domain/assistant_scope.dart';
import 'package:noura/features/assistant/domain/assistant_action.dart';
import 'package:noura/features/assistant/presentation/food_action_panel.dart';
import 'package:noura/features/assistant/presentation/review_assistant_panel.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/nutrition_diary/application/nutrition_add_controller.dart';
import 'package:noura/features/nutrition_diary/data/sqlite_nutrition_pending_store.dart';
import 'package:noura/features/nutrition_diary/domain/nutrition_food.dart';
import 'package:noura/features/progress/application/progress_host_providers.dart';
import 'package:noura/features/progress_review/application/review_providers.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show
        sqfliteFfiInit,
        databaseFactoryFfi,
        inMemoryDatabasePath,
        OpenDatabaseOptions;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../progress_review/review_app_host_test.dart' show AppFixture;
import '../workout/supabase_workout_session_source_test.dart' as sdk;
import 'food_action_test.dart' show catalog, clock;
import 'review_assistant_test.dart' show setupCase;

const config = SupabaseConfig(
  url: pilot.foodDevOrigin,
  publishableKey: 'sb_publishable_synthetic',
);
String pin(String id) =>
    sha256.convert(utf8.encode('noura-m5-food-v1/$id')).toString();

class _Auth extends AuthController {
  _Auth(this.owner, this.ready);
  final String owner;
  final bool ready;
  @override
  AuthViewState build() => AuthViewState(
    session: AuthSessionState(
      status: ready
          ? AuthStatus.signedInComplete
          : AuthStatus.signedInIncomplete,
      userId: owner,
    ),
  );
}

class _Rig {
  final fixture = AppFixture(0);
  final modes = <String>[];
  final plans = <Object?>[];
  int edgeStatus = 200;
  final challenge = nutritionUuid(), row = nutritionUuid();
  bool lose = false, drift = false, unused = false;
  String get owner => fixture.owner;
  late final SupabaseClient client = SupabaseClient(
    config.url,
    config.publishableKey,
    authOptions: const AuthClientOptions(autoRefreshToken: false),
    httpClient: MockClient((req) async {
      expect(req.method, 'POST');
      if (req.url.path == '/functions/v1/noura-assistant') {
        plans.add(jsonDecode(req.body));
        expect(req.url.origin, config.url);
        expect(req.url.query, isEmpty);
        expect(
          req.headers['Authorization'],
          'Bearer ${client.auth.currentSession!.accessToken}',
        );
        return http.Response.bytes(
          utf8.encode(
            jsonEncode(
              edgeStatus == 200
                  ? {'version': 1, 'intent': 'nutrition'}
                  : {'error': 'quota'},
            ),
          ),
          edgeStatus,
          request: req,
          headers: {'content-type': 'application/json'},
        );
      }
      expect(req.url.toString(), '${config.url}/rest/v1/rpc/m5_food_action_v1');
      expect(
        req.headers['Authorization'],
        'Bearer ${client.auth.currentSession!.accessToken}',
      );
      final data = jsonDecode(req.body) as Map<String, dynamic>;
      expect(
        data.keys,
        unorderedEquals([
          'p_mode',
          'p_key',
          'p_food',
          'p_day',
          'p_grams',
          'p_meal',
          'p_challenge',
          'p_offset_minutes',
        ]),
      );
      final mode = data['p_mode'] as String;
      modes.add(mode);
      final body = <String, dynamic>{
        'key': data['p_key'],
        'food': data['p_food'],
        'day': data['p_day'],
        'meal': data['p_meal'],
        'grams': '150.0000',
      };
      expect(data['p_grams'], '150.0000');
      if (mode == 'preview') {
        expect(data['p_challenge'], isNull);
        final src = catalog.source!;
        body.addAll({
          'status': 'preview',
          'challenge': challenge,
          'expires': clock.add(const Duration(minutes: 3)).toIso8601String(),
          'name': catalog.name,
          'source': src.reference,
          'version': src.version,
          'preparation': src.preparation,
          'attribution': src.attribution,
          'nutrients': {
            'kcal': drift ? '195.0001' : '195.0000',
            'protein': '4.0350',
            'carb': '42.3000',
            'fat': '0.4200',
          },
        });
      } else {
        expect(mode, anyOf('confirm', 'lookup', 'close_expired'));
        expect(data['p_challenge'], mode == 'confirm' ? challenge : null);
        if (lose && mode == 'confirm') {
          throw http.ClientException('synthetic lost response');
        }
        if (unused) {
          expect(mode, isNot('confirm'));
          body['status'] = mode == 'lookup'
              ? 'expired_unapplied'
              : 'closed_unapplied';
        } else {
          body.addAll({
            'status': 'applied',
            'resource_id': row,
            'result_version': 1,
            'replayed': mode == 'lookup',
          });
        }
      }
      return http.Response.bytes(
        utf8.encode(jsonEncode(body)),
        200,
        request: req,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }),
  );
  Future<void> install({
    String? id,
    String sid = sdk.sidA,
    Map<String, dynamic> extra = const {},
  }) async {
    final user = id ?? owner;
    final expiry = DateTime.now().toUtc().add(const Duration(hours: 1));
    final token = sdk.jwt(
      user,
      sid,
      expiry,
      claims: {
        'iss': '${config.url}/auth/v1',
        'role': 'authenticated',
        'aud': 'authenticated',
        'is_anonymous': false,
        'session_id': sid,
        'sub': user,
        'exp': expiry.millisecondsSinceEpoch ~/ 1000,
        ...extra,
      },
    );
    await client.auth.setInitialSession(
      jsonEncode({
        'access_token': token,
        'refresh_token': 'synthetic',
        'token_type': 'bearer',
        'user': {'id': user},
      }),
    );
  }

  late final SqliteNutritionPendingStore store;
  late final ProviderContainer container;
  late final AssistantScope scope;
  Future<void> open({
    String? id,
    String? digest,
    bool ready = true,
    bool recovery = true,
    bool hasPort = true,
    bool sqlite = true,
    bool enabled = true,
    bool review = true,
    bool manual = false,
    bool moduleText = false,
    bool ai = false,
    bool weight = false,
    bool workout = false,
    Map<String, dynamic> claims = const {},
  }) async {
    addTearDown(fixture.host.dispose);
    addTearDown(client.dispose);
    await install(id: id, extra: claims);
    final db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, version) => SqliteNutritionPendingStore.createSchema(db),
      ),
    );
    addTearDown(db.close);
    store = SqliteNutritionPendingStore(open: () async => db);
    final build = pilot.FoodPilotBuild(
      enabled: enabled,
      recovery: recovery,
      ownerDigest: digest ?? pin(owner),
      review: review,
      manual: manual,
      moduleText: moduleText,
      ai: ai,
      weight: weight,
      workout: workout,
    );
    container = ProviderContainer(
      overrides: [
        ...build.bindings(config: config, client: client),
        authControllerProvider.overrideWith(() => _Auth(owner, ready)),
        if (sqlite) nutritionPendingStoreProvider.overrideWithValue(store),
        if (hasPort)
          diaryRecoveryProvider.overrideWithValue(
            diaryRecovery(
              (o, current) => SupabaseFoodProofGateway(client, o, current),
            ),
          ),
        reviewAppHostProvider.overrideWithValue(fixture.host),
      ],
    );
    addTearDown(container.dispose);
    container.listen(reviewAppHostProvider, (_, _) {}, fireImmediately: true);
    await fixture.host.select(fixture.source.selection);
    final c = fixture.host.controller;
    scope = AssistantScope(c, fixture.host.capture(c.currentRequest!));
  }

  FoodProofFactory? get factory => container.read(foodProofFactoryProvider);
  ActionCoordinator action() {
    final captured = factory!;
    bool bound() => scope.current && identical(factory, captured);
    final food = FoodActions(
      owner: owner,
      current: bound,
      store: store,
      gateway: captured(scope),
      now: () => clock,
      nextKey: nutritionUuid,
    );
    return ActionCoordinator(
      bound,
      (input) => food.prepare(input as FoodInput, catalog),
    );
  }
}

FoodInput meal() => FoodInput(
  query: 'cơm trắng',
  quantity: '150',
  day: '2026-12-12',
  today: clock,
  meal: 2,
);

void main() {
  sqfliteFfiInit();
  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
    });
  });
  for (final mode in [
    'ready',
    'anonymous',
    'expired',
    'incomplete',
    'other sdk',
    'disabled',
  ]) {
    test('M6 manual log is isolated from pilot and media · $mode', () async {
      final r = _Rig();
      await r.open(
        digest: pin(nutritionUuid()),
        manual: mode != 'disabled',
        ai: true,
        moduleText: true,
        weight: true,
        workout: true,
        ready: mode != 'incomplete',
        id: mode == 'other sdk' ? nutritionUuid() : null,
        claims: {
          if (mode == 'anonymous') 'is_anonymous': true,
          if (mode == 'expired') 'exp': 1,
        },
      );
      expect(r.container.read(workoutManualWriteEnabledProvider), isFalse);
      expect(r.container.read(progressManualPolicyProvider).writes, isFalse);
      await sdk.drain();
      await r.container.pump();
      await sdk.drain();
      final policy = r.container.read(progressManualPolicyProvider);
      expect(policy.writes, mode == 'ready');
      expect(
        r.container.read(draftSpeechSessionProvider) != null,
        mode == 'ready',
      );
      expect(
        r.container.read(assistantSuggestionProvider) != null,
        mode == 'ready' && const bool.fromEnvironment('NOURA_M5_RECORDS'),
      );
      expect(
        r.container.read(draftTranscriptionProvider) != null,
        mode == 'ready' && const bool.fromEnvironment('NOURA_M6_GROQ_VOICE'),
      );
      expect(policy.native, isFalse);
      expect(
        r.container.read(workoutManualWriteEnabledProvider),
        mode == 'ready',
      );
      expect(r.container.read(assistantWeightOwnerProvider), isNull);
      expect(r.container.read(workoutWriteEnabledProvider), isFalse);
      expect(r.container.read(progressRuntimePolicyProvider).writes, isFalse);
      expect(r.factory, isNull);
      if (mode == 'ready') {
        expect(policy.manualRecordsOnly, isTrue);
        expect(policy.allowsCommand('phase_create', {}), isTrue);
        expect(policy.allowsCommand('photo_create', {}), isFalse);
        expect(policy.allowsMutationOwner(nutritionUuid()), isFalse);
        expect(policy.allowsQaProbe, isFalse);
        await r.install(id: nutritionUuid(), sid: sdk.sidB);
        await sdk.drain();
        await r.container.pump();
        expect(r.container.read(progressManualPolicyProvider).writes, isFalse);
        expect(r.container.read(workoutManualWriteEnabledProvider), isFalse);
        expect(r.container.read(draftSpeechSessionProvider), isNull);
        expect(r.container.read(assistantSuggestionProvider), isNull);
        expect(r.container.read(draftTranscriptionProvider), isNull);
      }
      expect(r.modes, isEmpty);
    });
  }
  for (final variant in [
    'on',
    'off',
    'foreign',
    'M6 non-pilot',
    'expired',
    'no review',
    'quota',
  ]) {
    test('Edge topics without writers · $variant', () async {
      final r = _Rig();
      await r.open(
        enabled: false,
        recovery: false,
        ai: variant != 'off',
        review: variant != 'no review',
        manual: variant == 'M6 non-pilot',
        digest: ['foreign', 'M6 non-pilot'].contains(variant)
            ? pin(nutritionUuid())
            : null,
        claims: {if (variant == 'expired') 'exp': 1},
      );
      final topics = r.container.listen(
        assistantSuggestionProvider,
        (_, _) {},
        fireImmediately: true,
      );
      expect(topics.read(), isNull);
      await sdk.drain();
      await r.container.pump();
      await sdk.drain();
      final factory = topics.read();
      expect(r.factory, isNull);
      expect(r.container.read(assistantWeightOwnerProvider), isNull);
      expect(r.container.read(workoutWriteEnabledProvider), isFalse);
      if (!['on', 'quota'].contains(variant) &&
          !(variant == 'M6 non-pilot' &&
              const bool.fromEnvironment('NOURA_M5_RECORDS'))) {
        expect(factory, isNull);
        expect(r.plans, isEmpty);
        return;
      }
      final send = factory!(r.scope);
      for (final tokens in [
        [IntentToken.add, IntentToken.meal, IntentToken.amount],
        [
          IntentToken.question,
          IntentToken.meal,
          IntentToken.add,
          IntentToken.range,
        ],
        [
          IntentToken.question,
          IntentToken.meal,
          IntentToken.sum,
          IntentToken.sum,
          IntentToken.range,
        ],
      ]) {
        await expectLater(send(IntentPlan(tokens)), throwsStateError);
      }
      expect(r.plans, isEmpty);
      if (variant == 'quota') r.edgeStatus = 429;
      final result = await IntentRouter(
        r.scope,
        send,
      ).answer('Tổng protein trong giai đoạn này');
      expect(r.plans, [
        {
          'version': 1,
          'tokens': ['question', 'meal', 'sum', 'range'],
        },
      ]);
      expect(result.contains('Đang dùng dữ liệu cục bộ'), variant == 'quota');
      expect(r.modes, isEmpty);
      await r.install(sid: sdk.sidB);
      await sdk.drain();
      await r.container.pump();
      await expectLater(
        send(
          IntentPlan([
            IntentToken.question,
            IntentToken.meal,
            IntentToken.range,
          ]),
        ),
        throwsStateError,
      );
      expect(r.plans, hasLength(1));
    });
  }
  for (final variant in [
    'weight',
    'workout',
    'both',
    'no text',
    'no review',
    'user',
    'other sdk',
    'incomplete',
    'anonymous',
    'expired',
  ]) {
    test('M5 independent module switches · $variant', () async {
      final r = _Rig();
      await r.open(
        enabled: false,
        review: variant != 'no review',
        ready: variant != 'incomplete',
        moduleText: variant != 'no text',
        weight: variant != 'workout',
        workout: variant != 'weight',
        digest: variant == 'user' ? pin(nutritionUuid()) : null,
        id: variant == 'other sdk' ? nutritionUuid() : null,
        claims: {
          if (variant == 'anonymous') 'is_anonymous': true,
          if (variant == 'expired') 'exp': 1,
        },
      );
      // An SDK snapshot alone cannot authorize either writer. Exercise
      // the first closed frame and then deliver the matching auth event.
      expect(r.container.read(assistantWeightOwnerProvider), isNull);
      expect(r.container.read(workoutWriteEnabledProvider), isFalse);
      final weightBinding = r.container.listen(
        assistantWeightSubmissionProvider,
        (_, _) {},
        fireImmediately: true,
      );
      await sdk.drain();
      await r.container.pump();
      await sdk.drain();
      expect(
        weightBinding.read().gateway != null,
        ['both', 'weight'].contains(variant),
      );
      expect(
        r.container.read(assistantWeightOwnerProvider),
        ['both', 'weight'].contains(variant) ? r.owner : null,
      );
      expect(
        r.container.read(workoutWriteEnabledProvider),
        ['both', 'workout'].contains(variant),
      );
      expect(r.container.read(progressRuntimePolicyProvider).writes, isFalse);
      expect(r.container.read(progressMutationGatewayProvider), isNull);
      expect(r.factory, isNull);
      expect(r.modes, isEmpty);
      if (variant == 'both') {
        final original = weightBinding.read();
        await r.install(id: nutritionUuid(), sid: sdk.sidB);
        await sdk.drain();
        await r.container.pump();
        expect(r.container.read(assistantWeightOwnerProvider), isNull);
        expect(r.container.read(workoutWriteEnabledProvider), isFalse);
        expect(weightBinding.read().gateway, isNull);
        expect(original.isEnabled, isFalse);
      }
    });
  }
  test(
    'M5 weight policy cannot opt into photos, phases, deletion or another owner',
    () {
      final owner = nutritionUuid();
      final p = ProgressRuntimePolicy.forAssistantWeight(config, owner);
      expect(p.allowsWritesTo(pilot.foodDevOrigin), isTrue);
      expect(p.allowsWritesTo('https://other.invalid'), isFalse);
      expect(p.allowsMutationOwner(nutritionUuid()), isFalse);
      expect(p.bindCandidateOwner(nutritionUuid()).writes, isFalse);
      expect(p.allowsQaProbe, isFalse);
      expect(p.native, isFalse);
      for (final op in [
        'phase_patch',
        'phase_create',
        'phase_delete',
        'metric_restore',
        'metric_delete',
        'preference_set',
        'photo_attach',
      ]) {
        expect(p.allowsCommand(op, {'weight_kg': '70'}), isFalse);
      }
      expect(p.allowsCommand('metric_patch', {'waist_cm': '77'}), isFalse);
      expect(
        p.allowsCommand('metric_create', {'weight_kg': '70', 'waist_cm': '77'}),
        isFalse,
      );
      expect(
        p.allowsCommand('metric_create', {'weight_kg': '70', 'waist_cm': null}),
        isTrue,
      );
      expect(p.allowsCommand('metric_patch', {'weight_kg': '70'}), isTrue);
      expect(
        () => ProgressRuntimePolicy.forAssistantWeight(config, 'bad'),
        throwsStateError,
      );
      expect(
        () => ProgressRuntimePolicy.forAssistantWeight(
          const SupabaseConfig(
            url: 'https://other.invalid',
            publishableKey: 'sb_publishable_synthetic',
          ),
          owner,
        ),
        throwsStateError,
      );
    },
  );
  test(
    'Dedicated host rejects other origins, non-Android and malformed builds',
    () {
      const build = pilot.FoodPilotBuild(
        enabled: true,
        recovery: true,
        ownerDigest: '',
      );
      expect(build.allows('x'), isFalse);
      expect(
        build.supports(
          const SupabaseConfig(
            url: 'https://other.invalid',
            publishableKey: 'sb_publishable_test',
          ),
        ),
        isFalse,
      );
      expect(
        build.supports(
          const SupabaseConfig(
            url: pilot.foodDevOrigin,
            publishableKey: 'sb_secret_blocked',
          ),
        ),
        isFalse,
      );
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(build.supports(config), isFalse);
    },
  );
  for (final reason in [
    'off',
    'recovery',
    'sqlite',
    'port',
    'digest',
    'profile',
    'user',
    'anonymous',
    'expired',
    'sid',
    'issuer',
    'role',
  ]) {
    test('Reject $reason before any network call', () async {
      final r = _Rig();
      await r.open(
        enabled: reason != 'off',
        recovery: reason != 'recovery',
        sqlite: reason != 'sqlite',
        hasPort: reason != 'port',
        digest: reason == 'digest' ? pin('other') : null,
        ready: reason != 'profile',
        id: reason == 'user' ? nutritionUuid() : null,
        claims: {
          if (reason == 'anonymous') 'is_anonymous': true,
          if (reason == 'expired') 'exp': 1,
          if (reason == 'sid') 'session_id': 'not-a-session',
          if (reason == 'issuer') 'iss': 'https://other.invalid/auth/v1',
          if (reason == 'role') 'role': 'anon',
        },
      );
      expect(r.factory, isNull);
      expect(r.modes, isEmpty);
    });
  }
  for (final flow in [
    'cancel',
    'confirm',
    'loss',
    'same owner new session',
    'session revoked',
    'drift',
    'refresh',
    'other host',
  ]) {
    test('Food pilot, SQLite and simulated SDK · $flow', () async {
      final r = _Rig();
      await r.open();
      expect(r.container.read(supabaseClientProvider), same(r.client));
      expect(r.container.read(progressReadEnabledProvider), isTrue);
      expect(r.factory, isNotNull);
      if (flow == 'other host') {
        final other = await setupCase(0);
        expect(() => r.factory!(other.scope), throwsStateError);
        return;
      }
      r.lose = flow == 'loss';
      r.drift = flow == 'drift';
      final a = r.action();
      await a.review(meal());
      expect(r.modes, ['preview']);
      if (r.drift) {
        expect(a.stage, ActionStage.rejected);
        expect(a.preview, isNull);
        expect(await r.store.load(r.owner), isNull);
        return;
      }
      expect(a.preview?.summary, contains('195.0000 kcal'));
      expect(await r.store.load(r.owner), isNull);
      final ticket = a.preview!;
      if (flow == 'cancel') {
        a.cancel();
      } else if (flow == 'session revoked') {
        await r.install(sid: sdk.sidB);
        r.fixture.host.revoke();
        expect(a.stage, ActionStage.revoked);
        expect(a.preview, isNull);
      } else if (flow == 'same owner new session') {
        // Force a delayed host notification. No POST can escape even if
        // the local pending queue is already reserved before the SDK check.
        await r.install(sid: sdk.sidB);
        expect(() => r.factory!(r.scope), throwsStateError);
      } else if (flow == 'refresh') {
        await r.fixture.host.select(r.fixture.source.selection);
        expect(r.scope.current, isFalse);
      }
      await Future.wait([
        a.confirm(ticket, warningsAccepted: true),
        a.confirm(ticket, warningsAccepted: true),
      ]);
      final pending = await r.store.load(r.owner);
      if (flow == 'loss' || flow == 'same owner new session') {
        expect(r.modes, flow == 'loss' ? ['preview', 'confirm'] : ['preview']);
        expect(a.stage, ActionStage.unknown);
        expect(pending, isNotNull);
        if (flow == 'loss') {
          await r.install(sid: sdk.sidB);
          final recovery = r.container.read(diaryRecoveryProvider)!;
          expect(
            await recovery(
              owner: r.owner,
              pending: pending!,
              store: r.store,
              current: () => true,
              closeExpired: false,
            ),
            DiaryRecovery.applied,
          );
          expect(r.modes, ['preview', 'confirm', 'lookup']);
          expect(await r.store.load(r.owner), isNull);
        } else {
          // The ticket has since expired on the simulated server.
          r.unused = true;
          final recovery = r.container.read(diaryRecoveryProvider)!;
          Future<DiaryRecovery> resolve(bool close) => recovery(
            owner: r.owner,
            pending: pending!,
            store: r.store,
            current: () => true,
            closeExpired: close,
          );
          expect(await resolve(false), DiaryRecovery.expired);
          expect((await r.store.load(r.owner))?.key, pending!.key);
          expect(await resolve(true), DiaryRecovery.closed);
          expect(r.modes, ['preview', 'lookup', 'close_expired']);
          expect(await r.store.load(r.owner), isNull);
        }
      } else {
        expect(
          r.modes,
          flow == 'confirm' ? ['preview', 'confirm'] : ['preview'],
        );
        expect(pending, isNull);
        if (flow == 'confirm') expect(a.stage, ActionStage.applied);
      }
    });
  }
  testWidgets('Text-only chat opens one meal without microphone', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = null;
    final fixture = await setupCase(0);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ReviewAssistantPanel(
                scope: fixture.scope,
                foodTextPilot: true,
                foodSpeech: false,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Hỏi về giai đoạn này'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField),
      'Thêm 150 gram cơm trắng vào bữa 2 hôm nay',
    );
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(find.text('Món ăn, số gam và bữa'), findsOneWidget);
    expect(find.text('Nói một món ăn'), findsNothing);
    expect(find.byIcon(Icons.mic_none), findsNothing);
    expect(find.textContaining('Mỗi lần chọn món'), findsOneWidget);
    expect(find.textContaining('10 lần trong 60 giây'), findsOneWidget);
    expect(find.textContaining('Bạn có một lượt'), findsNothing);
  });
  testWidgets('Vosk food stays editable until analysis and never auto-confirms', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = null;
    final fixture = await setupCase(0);
    const channel = MethodChannel('noura/m5/speech');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var listens = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'listen');
      listens++;
      return [
        'thêm hai trăm gam cơm gạo trắng nấu chín vào bữa hai hôm nay',
        'thêm một trăm năm mươi gam cơm gạo trắng nấu chín vào bữa hai hôm nay',
      ];
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ReviewAssistantPanel(
                scope: fixture.scope,
                foodTextPilot: true,
                foodSpeech: true,
              ),
            ),
          ),
        ),
      ),
    );
    Future<void> press(String text) async {
      final f = find.text(text);
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    await press('Hỏi về giai đoạn này');
    await press('Thêm một món vào nhật ký');
    expect(find.textContaining('Mỗi lần chọn món'), findsOneWidget);
    expect(find.textContaining('10 lần trong 60 giây'), findsOneWidget);
    expect(find.textContaining('Bạn có một lượt'), findsNothing);
    expect(find.textContaining('có thể nghe sai'), findsOneWidget);
    expect(listens, 0);
    await press('Nói một món ăn');
    await press(
      'thêm một trăm năm mươi gam cơm gạo trắng nấu chín vào bữa hai hôm nay',
    );
    await press('Dùng chữ số');
    expect(find.byType(FoodActionPanel), findsNothing);
    await press('Phân tích câu đã sửa');
    expect(listens, 1);
    expect(find.textContaining('Chưa ghi nhật ký'), findsOneWidget);
    final action = tester.widget<FoodActionPanel>(find.byType(FoodActionPanel));
    expect(action.input.grams.decimal, '150.0000');
    expect(action.input.meal, 2);
    await press('Xóa lời nói');
    expect(find.byType(FoodActionPanel), findsNothing);
    expect(find.textContaining('Chưa ghi nhật ký'), findsNothing);
  });
}
