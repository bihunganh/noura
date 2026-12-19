import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/config/configuration_required_page.dart';
import 'features/food_logging/data/private_food_gateway.dart';
import 'core/config/m6_dev_build.dart';
import 'core/config/supabase_config.dart';
import 'features/assistant/application/intent_router.dart';
import 'features/assistant/presentation/natural_input.dart';
import 'features/assistant/data/assistant_suggestion.dart';
import 'features/assistant/data/food_preview_gateway.dart';
import 'features/assistant/data/voice_transcription.dart';
import 'features/assistant/presentation/food_action_panel.dart';
import 'features/auth/application/auth_controller.dart';
import 'features/auth/data/social_auth.dart';
import 'features/nutrition_diary/application/nutrition_add_controller.dart';
import 'features/nutrition_diary/data/sqlite_nutrition_pending_store.dart';
import 'features/progress/application/progress_host_providers.dart';
import 'features/progress/application/progress_submission_providers.dart';
import 'features/progress_review/application/review_providers.dart';
import 'features/workout/application/workout_host_providers.dart';
import 'features/progress/application/progress_android_photo_providers.dart';
import 'features/progress/application/progress_runtime_policy.dart';
import 'features/progress/data/progress_candidate_http.dart'
    show progressCandidatePostgrestOptions;
import 'main.dart' show startNouraApp;
import 'features/nutrition_diary/application/daily_goal_provider.dart';
import 'features/nutrition_diary/application/nutrition_diary_controller.dart';
import 'features/progress_review/domain/nutrition_adherence.dart';

const foodDevOrigin = 'https://wuhxwgbhioooibquvbrt.supabase.co';

/// The digest only limits UI exposure. The SQL pilot, not this APK, authorizes writes.
final class FoodPilotBuild {
  const FoodPilotBuild({
    this.enabled = const bool.fromEnvironment('NOURA_M5_FOOD_PILOT'),
    this.recovery = const bool.fromEnvironment('NOURA_M5_FOOD_RECOVERY'),
    this.ownerDigest = const String.fromEnvironment(
      'NOURA_M5_FOOD_OWNER_SHA256',
    ),
    this.review = const bool.fromEnvironment('NOURA_REVIEW_FULL_READ_V1'),
    this.moduleText = const bool.fromEnvironment('NOURA_M5_MODULE_TEXT'),
    this.ai = const bool.fromEnvironment('NOURA_M5_EDGE_TOPIC'),
    this.weight = const bool.fromEnvironment('NOURA_M5_WEIGHT_ACT'),
    this.workout = const bool.fromEnvironment('NOURA_M5_WORKOUT_ACT'),
    this.manual = const bool.fromEnvironment('NOURA_M6_MANUAL_LOG'),
  });
  final bool enabled, recovery, review;
  final bool moduleText, weight, workout, ai, manual;
  final String ownerDigest;

  bool _matches(String owner) =>
      RegExp(r'^[0-9a-f]{64}$').hasMatch(ownerDigest) &&
      sha256.convert(utf8.encode('noura-m5-food-v1/$owner')).toString() ==
          ownerDigest;

  bool allows(String owner) => enabled && recovery && _matches(owner);

  String? _moduleOwner(Ref ref, SupabaseClient client) {
    final owner = _verifiedOwner(ref, client);
    return owner != null && _matches(owner) ? owner : null;
  }

  String? _verifiedOwner(Ref ref, SupabaseClient client) {
    final auth = ref.watch(authControllerProvider.select((s) => s.session));
    final sdk = ref.watch(workoutSdkSessionSourceProvider);
    void changed() => ref.invalidateSelf();
    sdk.addListener(changed);
    ref.onDispose(() => sdk.removeListener(changed));
    final owner = auth.userId;
    final session = client.auth.currentSession;
    if (!review ||
        !auth.onboardingComplete ||
        owner == null ||
        sdk.identity?.ownerId != owner ||
        !RegExp(
          r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$',
        ).hasMatch(owner) ||
        session == null ||
        !identical(client, ref.watch(supabaseClientProvider)) ||
        !_eligible(session, owner)) {
      return null;
    }
    return owner;
  }

  bool supports(SupabaseConfig config) =>
      m6DevBuild &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      config.isValid &&
      config.normalizedUrl == foodDevOrigin &&
      !const bool.fromEnvironment('NOURA_M5_VOICE_DEV') &&
      !const bool.fromEnvironment('NOURA_M5_STT_CHECK');

  List<Override> bindings({
    required SupabaseConfig config,
    required SupabaseClient client,
  }) {
    if (!supports(config) || client.rest.url != '$foodDevOrigin/rest/v1') {
      throw StateError('Cấu hình thử nghiệm không phù hợp.');
    }
    return [
      supabaseClientProvider.overrideWithValue(client),
      if (manual && const bool.fromEnvironment('NOURA_M5_RECORDS'))
        nutritionDiaryCalendarProvider.overrideWithValue(
          () => DateTime.now().toUtc().add(const Duration(hours: 7)),
        ),
      if (manual && const bool.fromEnvironment('NOURA_M5_RECORDS'))
        socialAuthProvider.overrideWithValue(M6SocialAuth(config, client)),
      if (review) ...[
        progressRuntimeConfigProvider.overrideWithValue(config),
        progressReadEnabledProvider.overrideWithValue(true),
        if (manual && const bool.fromEnvironment('NOURA_M5_RECORDS'))
          dailyGoalWriterProvider.overrideWithValue((
            owner,
            date,
            kcal,
            expectedRecordedAt,
          ) async {
            final session = client.auth.currentSession;
            if (session == null ||
                !_eligible(session, owner) ||
                date != goalDay(DateTime.now())) {
              throw StateError('Goal session changed');
            }
            // Compare against the version shown when the sheet was opened,
            // including a previous day's goal that carried forward to today.
            final Object? saved;
            try {
              saved = await client.rpc(
                'noura_save_daily_goal',
                params: {
                  'p_owner': owner,
                  'p_day': date,
                  'p_kcal': kcal,
                  'p_expected_recorded_at': expectedRecordedAt
                      .toUtc()
                      .toIso8601String(),
                },
              );
            } on PostgrestException catch (error) {
              if (error.code == '40001') throw GoalRevisionConflict();
              rethrow;
            }
            if (!identical(client.auth.currentSession, session) ||
                !_eligible(session, owner) ||
                saved is! Map ||
                saved['user_id'] != owner ||
                saved['recorded_at'] is! String ||
                !DateTime.parse(
                  saved['recorded_at'] as String,
                ).isAfter(expectedRecordedAt) ||
                saved['effective_on'] != date ||
                saved['daily_calories'] != kcal) {
              throw StateError('Unconfirmed goal');
            }
          }),
        dailyGoalReaderProvider.overrideWithValue((owner, date) async {
          final session = client.auth.currentSession;
          if (session == null || !_eligible(session, owner)) {
            throw StateError('Session');
          }
          final rows = await client
              .from('noura_daily_goals')
              .select(
                'user_id,effective_on,recorded_at,daily_calories,protein_grams,immediate,carbohydrate_grams,fat_grams,maintenance,suggested,min_kcal,max_kcal',
              )
              .eq('user_id', owner)
              .lte('effective_on', date)
              .order('effective_on', ascending: false)
              .limit(1);
          if (!identical(client.auth.currentSession, session) ||
              !_eligible(session, owner)) {
            throw StateError('Session');
          }
          return GoalHistory(owner, DateTime.now().toUtc(), rows).on(date);
        }),
        weeklyGoalReaderProvider.overrideWithValue((owner, sunday) async {
          final session = client.auth.currentSession;
          if (session == null || !_eligible(session, owner)) {
            throw StateError('Session');
          }
          final rows = await client
              .from('noura_daily_goals')
              .select(
                'user_id,effective_on,recorded_at,daily_calories,protein_grams,immediate',
              )
              .eq('user_id', owner)
              .lte('effective_on', sunday)
              .order('effective_on', ascending: false)
              .limit(8);
          if (!identical(client.auth.currentSession, session) ||
              !_eligible(session, owner)) {
            throw StateError('Session');
          }
          return GoalHistory(owner, DateTime.now().toUtc(), rows);
        }),
      ],
      if (const bool.fromEnvironment('NOURA_M5_RECORDS') &&
          enabled &&
          recovery &&
          review &&
          moduleText &&
          weight &&
          workout) ...[
        progressRuntimePolicyProvider.overrideWith((ref) {
          final owner = _moduleOwner(ref, client);
          if (owner == null) return const ProgressRuntimePolicy.closed();
          return ProgressRuntimePolicy.integrated(config, owner);
        }),
        progressAndroidPrivateMediaOverride(),
      ],
      if (manual &&
          review &&
          recovery &&
          enabled &&
          moduleText &&
          weight &&
          workout) ...[
        if (const bool.fromEnvironment('NOURA_M6_GROQ_VOICE'))
          draftTranscriptionProvider.overrideWith((ref) {
            final owner = _verifiedOwner(ref, client);
            final session = client.auth.currentSession;
            if (owner == null || session == null) return null;
            var live = true;
            ref.onDispose(() => live = false);
            return edgeTranscription(
              client,
              () =>
                  live &&
                  ref.mounted &&
                  identical(session, client.auth.currentSession) &&
                  _eligible(session, owner),
            );
          }),
        // The voice session grants no pilot actions or server writes.
        draftSpeechSessionProvider.overrideWith((ref) {
          if (_verifiedOwner(ref, client) == null) return null;
          return Object();
        }),
        workoutManualWriteEnabledProvider.overrideWith(
          (ref) => _verifiedOwner(ref, client) != null,
        ),
        privateFoodPortProvider.overrideWith(
          (ref) => _verifiedOwner(ref, client) == null
              ? null
              : PrivateFoodGateway(client),
        ),
        progressPhotoPolicyProvider.overrideWith(
          (ref) => ProgressRuntimePolicy.forM6PrivatePhotos(
            config,
            _verifiedOwner(ref, client),
          ),
        ),
        progressManualPolicyProvider.overrideWith((ref) {
          final user = _verifiedOwner(ref, client);
          if (user == null) return const ProgressRuntimePolicy.closed();
          final existing = ref.watch(progressRuntimePolicyProvider);
          if (existing.writes && existing.allowsMutationOwner(user)) {
            return existing;
          }
          return ProgressRuntimePolicy.forManualRecords(config, user);
        }),
      ],
      if (ai && review)
        assistantSuggestionProvider.overrideWith((ref) => _topics(ref, client)),
      if (enabled && recovery)
        foodProofFactoryProvider.overrideWith((ref) => _factory(ref, client)),
      if (moduleText && review && weight)
        assistantWeightOwnerProvider.overrideWith(
          (ref) => _moduleOwner(ref, client),
        ),
      // This is the actual M2 workspace and durable queue. The M2 writer
      // opt-in also enables manual M2 editing for this actor.
      if (moduleText && review && workout)
        workoutWriteEnabledProvider.overrideWith(
          (ref) => _moduleOwner(ref, client) != null,
        ),
    ];
  }

  // Topic classification does not require a writer or authorize any mutation.
  SuggestionFactory? _topics(Ref ref, SupabaseClient client) {
    // M6 lets every verified profile request read-only topic classification.
    // The legacy pilot and all action bindings keep their own owner pin.
    final owner = manual && const bool.fromEnvironment('NOURA_M5_RECORDS')
        ? _verifiedOwner(ref, client)
        : _moduleOwner(ref, client);
    final session = client.auth.currentSession;
    if (owner == null || session == null) return null;
    var live = true;
    ref.onDispose(() => live = false);
    return (scope) {
      bool current() {
        if (!live ||
            !ref.mounted ||
            !scope.current ||
            scope.selection.owner != owner ||
            !identical(session, client.auth.currentSession) ||
            !_eligible(session, owner) ||
            !ref.exists(reviewAppHostProvider)) {
          return false;
        }
        final host = ref.read(reviewAppHostProvider);
        return host != null &&
            host.current &&
            host.session.ownerId == owner &&
            identical(host.controller, scope.controller);
      }

      return edgeSuggestion(client, current)(scope);
    };
  }

  FoodProofFactory? _factory(Ref ref, SupabaseClient client) {
    final auth = ref.watch(
      authControllerProvider.select((state) => state.session),
    );
    final owner = auth.userId;
    if (!auth.onboardingComplete ||
        owner == null ||
        !allows(owner) ||
        !identical(ref.watch(supabaseClientProvider), client) ||
        ref.watch(diaryRecoveryProvider) == null ||
        ref.watch(nutritionPendingStoreProvider)
            is! SqliteNutritionPendingStore) {
      return null;
    }
    final session = client.auth.currentSession;
    if (session == null || !_eligible(session, owner)) return null;
    var live = true;
    ref.onDispose(() => live = false);
    bool current() =>
        live &&
        ref.mounted &&
        identical(client.auth.currentSession, session) &&
        identical(ref.read(authControllerProvider).session, auth) &&
        _eligible(session, owner);
    return (scope) {
      if (!current() ||
          !scope.current ||
          scope.selection.owner != owner ||
          !ref.exists(reviewAppHostProvider)) {
        throw StateError('Phiên không còn hiệu lực.');
      }
      final host = ref.read(reviewAppHostProvider);
      if (host == null ||
          host.session.ownerId != owner ||
          !identical(host.controller, scope.controller) ||
          !host.current) {
        throw StateError('Tổng kết đã thay đổi.');
      }
      return SupabaseFoodProofGateway(
        client,
        owner,
        () =>
            current() &&
            host.current &&
            scope.current &&
            ref.exists(reviewAppHostProvider) &&
            identical(ref.read(reviewAppHostProvider), host),
      );
    };
  }
}

// Reject malformed, expired or misrouted sessions locally. JWT signature,
// revocation and the pilot window are still checked by the server.
bool _eligible(Session session, String owner) {
  try {
    final parts = session.accessToken.split('.');
    if (session.user.id != owner ||
        parts.length != 3 ||
        parts.any((p) => p.isEmpty)) {
      return false;
    }
    final claims = jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
    );
    if (claims is! Map<String, dynamic>) return false;
    final sid = claims['session_id'], exp = claims['exp'];
    return claims['iss'] == '$foodDevOrigin/auth/v1' &&
        claims['aud'] == 'authenticated' &&
        claims['role'] == 'authenticated' &&
        claims['is_anonymous'] == false &&
        claims['sub'] == owner &&
        sid is String &&
        RegExp(
          r'^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$',
        ).hasMatch(sid) &&
        exp is int &&
        exp > DateTime.now().millisecondsSinceEpoch ~/ 1000;
  } catch (_) {
    return false;
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const build = FoodPilotBuild();
  final config = SupabaseConfig.fromEnvironment();
  if (!build.supports(config)) {
    runApp(
      ConfigurationRequiredPage(
        config: config,
        startupError: 'Cần cấu hình NOURA DEV hợp lệ cho Android thử nghiệm.',
      ),
    );
    return;
  }
  await startNouraApp(
    configOverride: config,
    authOptionsOverride:
        build.manual && const bool.fromEnvironment('NOURA_M5_RECORDS')
        ? M6SocialAuth.options
        : null,
    progressCandidateRestOptions: const bool.fromEnvironment('NOURA_M5_RECORDS')
        ? progressCandidatePostgrestOptions
        : null,
    progressCandidateBindings: build.bindings,
  );
}
