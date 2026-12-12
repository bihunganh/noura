import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/application/auth_controller.dart';
import '../../auth/domain/auth_models.dart';
import 'progress_host_providers.dart';
import 'progress_media_host_binding.dart';
import 'progress_private_media_controller.dart';

/// No production adapter is selected implicitly by route, config or read opt-in.
/// A future reviewed runtime composition must supply its own gateway.
final progressPrivateMediaGatewayProvider =
    Provider.autoDispose<ProgressPrivateMediaGateway?>((ref) => null);

final progressPrivateMediaControllerProvider =
    Provider.autoDispose<ProgressPrivateMediaController>((ref) {
      final controller = ProgressPrivateMediaController(
        gateway: ref.watch(progressPrivateMediaGatewayProvider),
      );
      final lifecycle = _ProgressMediaLifecycleBinding(controller);
      ref.onDispose(() {
        lifecycle.dispose();
        controller.dispose();
      });
      return controller;
    });

/// This observer lives with the private viewer, including while its route is
/// mounted in a background app. It never reads, writes, or changes Auth/drafts.
final class _ProgressMediaLifecycleBinding with WidgetsBindingObserver {
  _ProgressMediaLifecycleBinding(this.controller) {
    binding = WidgetsBinding.instance;
    controller.setForeground(
      binding.lifecycleState == AppLifecycleState.resumed,
    );
    binding.addObserver(this);
  }

  final ProgressPrivateMediaController controller;
  late final WidgetsBinding binding;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    controller.setForeground(state == AppLifecycleState.resumed);
  }

  void dispose() => binding.removeObserver(this);
}

final progressMediaHostBindingProvider =
    Provider.autoDispose<ProgressMediaHostBinding>((ref) {
      // Initialize Progress/profile binding before attaching the media observer.
      ref.watch(progressHostBindingProvider);
      final auth = ValueNotifier<AuthSessionState>(
        ref.read(authControllerProvider).session,
      );
      ref.listen(
        authControllerProvider,
        (_, next) => auth.value = next.session,
      );
      final host = ProgressMediaHostBinding(
        progress: ref.watch(progressControllerProvider),
        media: ref.watch(progressPrivateMediaControllerProvider),
        bindings: ref.watch(progressMediaSnapshotBindingsProvider),
        source: ref.watch(progressHostSessionSourceProvider),
        auth: auth,
      );
      ref.onDispose(() {
        host.dispose();
        auth.dispose();
      });
      return host;
    });
