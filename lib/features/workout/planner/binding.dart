import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/application/auth_controller.dart';
import '../../auth/domain/auth_models.dart';
import '../application/workout_host_providers.dart';
import 'book.dart';

final planBookProvider = Provider<PlanBook?>((ref) {
  // Rebuilding this provider clears native alarms. Profile-only changes
  // must not revoke an otherwise unchanged session.
  final auth = ref.watch(
    authControllerProvider.select(
      (a) => (status: a.session.status, userId: a.session.userId),
    ),
  );
  if (auth.status != AuthStatus.signedInComplete ||
      auth.userId == null ||
      !ref.watch(workoutManualWriteEnabledProvider) ||
      ref.watch(workoutRuntimeConfigProvider) == null) {
    return null;
  }
  final source = ref.watch(workoutSdkSessionSourceProvider);
  final identity = source.identity;
  // The SDK may catch up after the auth view has switched owners.
  void changed() {
    if (!identical(source.identity, identity)) {
      ref.invalidateSelf();
    }
  }

  source.addListener(changed);
  ref.onDispose(() => source.removeListener(changed));
  if (identity == null || identity.ownerId != auth.userId) return null;
  final client = ref.watch(supabaseClientProvider);
  final book = PlanBook(
    identity.ownerId,
    client: client,
    valid: () =>
        ref.mounted &&
        identical(identity, source.identity) &&
        client.auth.currentSession?.user.id == auth.userId,
  );
  ref.onDispose(() {
    book.revoke();
    unawaited(PlanBook.signOut());
    scheduleMicrotask(book.dispose);
  });
  unawaited(book.load());
  return book;
});
