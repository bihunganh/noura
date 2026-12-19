import 'dart:async';
import '../domain/nutrition_adherence.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/application/auth_controller.dart';
import '../../auth/domain/auth_models.dart';
import '../../nutrition_diary/application/nutrition_diary_controller.dart';
import '../../nutrition_diary/data/nutrition_diary_reader.dart';
import '../../nutrition_diary/data/supabase_nutrition_diary_source.dart';
import '../../progress/application/progress_host_providers.dart';
import '../../progress/application/progress_runtime_policy.dart';
import '../../progress/data/supabase_progress_gateway.dart';
import '../../workout/application/workout_host_providers.dart';
import '../data/module_review_source.dart';
import '../data/review_progress_gateway.dart';
import '../data/workout_review_capture.dart';
import 'review_app_host.dart';
import 'review_session_phase_bridge.dart';

/// M1 calendar-day budget. Longer selections still show Workout/Progress.
final reviewNutritionDaysProvider = Provider<int>((_) => 31);

final reviewVerifiedReadProvider = Provider.autoDispose<ReviewVerifiedRead?>((
  ref,
) {
  final config = ref.watch(progressRuntimeConfigProvider);
  final sdk = ref.watch(progressSdkSessionSourceProvider);
  if (!ref.watch(progressReadEnabledProvider) ||
      config == null ||
      sdk == null) {
    return null;
  }
  final reader = SupabaseProgressGateway(
    config: config,
    source: sdk,
    policy: ref.watch(progressRuntimePolicyProvider),
  );
  ref.onDispose(reader.dispose);
  return reader.readWithDecoder;
});

final reviewAppHostProvider = Provider.autoDispose<ReviewAppHost?>((ref) {
  final auth = ref.watch(authControllerProvider.select((s) => s.session));
  final raw = ref.watch(authenticationGatewayProvider);
  final owner = auth.userId;
  if (auth.status != AuthStatus.signedInComplete ||
      owner == null ||
      raw.currentSession?.userId != owner) {
    return null;
  }
  final source = ref.watch(progressHostSessionSourceProvider);
  final read = ref.watch(reviewVerifiedReadProvider);
  final diary = ref.watch(nutritionDiarySourceProvider);
  final workout = ref.watch(workoutReadGatewayProvider);
  final sdk = workout == null
      ? null
      : ref.watch(workoutSdkSessionSourceProvider);
  final session = NutritionDiarySession(owner);
  var live = true;
  bool current() =>
      live &&
      ref.mounted &&
      raw.currentSession?.userId == owner &&
      identical(ref.read(authControllerProvider).session, auth);
  final windows = Expando<Map<String, SupabaseNutritionDiarySource>>();
  final host = ReviewAppHost(
    maxDays: ref.watch(reviewNutritionDaysProvider),
    session: ReviewHostSession(ownerId: owner, isCurrent: current),
    currentScope: () => source?.scope,
    gateway: read == null
        ? null
        : ReviewProgressGateway(read, () => source?.scope),
    goalReader: (lease) async {
      lease.requireCurrent(lease.request);
      final client = ref.read(supabaseClientProvider);
      final identity = client.auth.currentSession;
      if (identity == null ||
          identity.user.id != owner ||
          lease.owner != owner) {
        throw StateError('Goal context expired');
      }
      // One version per civil day, plus the latest preceding version.
      final rows = await client
          .from('noura_daily_goals')
          .select(
            'user_id,effective_on,recorded_at,daily_calories,protein_grams,immediate',
          )
          .eq('user_id', owner)
          .lte('effective_on', lease.request.selection.range.end.value)
          .order('effective_on', ascending: false)
          .limit(32);
      lease.requireCurrent(lease.request);
      if (!current() || !identical(client.auth.currentSession, identity)) {
        throw StateError('Goal session replaced');
      }
      return GoalHistory(owner, DateTime.now().toUtc(), rows);
    },
    day: (lease, date) async {
      lease.requireCurrent(lease.request);
      var days = windows[lease];
      if (days == null) {
        final source = diary?.call();
        if (source is! SupabaseNutritionDiarySource) {
          throw StateError('Diary unavailable.');
        }
        final range = lease.request.selection.range;
        days = await source.captureReviewWindow(
          owner: owner,
          first: range.start.value,
          last: range.end.value,
          requireCurrent: () => lease.requireCurrent(lease.request),
        );
        lease.requireCurrent(lease.request);
        windows[lease] = days;
      }
      final day = days[date];
      if (day == null) throw StateError('Day is outside the selected range.');
      final receipt = await day.captureDay(owner, date);
      lease.requireCurrent(lease.request);
      return ReviewNutritionDayLease(
        lease: lease,
        date: date,
        source: day,
        session: session,
        currentSession: () => current() ? session : null,
        revision: receipt.revision,
        loadedAt: receipt.observed,
        expectedRows: receipt.count,
        isCurrent: () => current() && receipt.current(),
      );
    },
    history: (lease) async {
      final identity = sdk?.identity;
      if (sdk == null ||
          workout == null ||
          identity == null ||
          identity.ownerId != owner) {
        throw StateError('Workout unavailable.');
      }
      final token = sdk.capture(identity);
      return captureReviewWorkoutHistory(
        lease: lease,
        gateway: workout,
        identity: identity,
        isCurrent: () => current() && token.isCurrent,
      );
    },
  );
  void lock() {
    if (!live) return;
    live = false;
    host.revoke();
  }

  void sourceChanged() {
    lock();
    if (ref.mounted) ref.invalidateSelf();
  }

  final subscription = raw.sessionChanges.listen(
    (_) => lock(),
    onError: (Object _, StackTrace _) => lock(),
    onDone: lock,
  );
  source?.addListener(sourceChanged);
  sdk?.addListener(sourceChanged);
  ref.onDispose(() {
    live = false;
    source?.removeListener(sourceChanged);
    sdk?.removeListener(sourceChanged);
    unawaited(subscription.cancel());
    host.dispose();
  });
  return host;
});
