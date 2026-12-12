import 'dart:async';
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

/// Sequential M1 request budget. Longer selections still show Workout/Progress.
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
  final host = ReviewAppHost(
    maxDays: ref.watch(reviewNutritionDaysProvider),
    session: ReviewHostSession(ownerId: owner, isCurrent: current),
    currentScope: () => source?.scope,
    gateway: read == null
        ? null
        : ReviewProgressGateway(read, () => source?.scope),
    day: (lease, date) async {
      lease.requireCurrent(lease.request);
      final day = diary?.call();
      if (day is! SupabaseNutritionDiarySource) {
        throw StateError('Diary unavailable.');
      }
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
