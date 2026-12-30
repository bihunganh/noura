import 'progress_runtime_policy.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/supabase_config.dart';
import '../../auth/application/auth_controller.dart';
import '../../auth/domain/auth_models.dart';
import '../data/supabase_progress_gateway.dart';
import '../domain/progress.dart';
import 'progress_controller.dart';
import 'progress_host_binding.dart';
import 'progress_media_host_binding.dart';

/// Deployment opt-in is separate from the permanently closed mutation gate.
/// Merely opening the Progress route must not initialize SDK/network/storage.
final progressReadEnabledProvider = Provider<bool>((ref) => false);
final progressRuntimeConfigProvider = Provider<SupabaseConfig?>((ref) => null);

final progressMediaSnapshotBindingsProvider =
    Provider.autoDispose<ProgressMediaSnapshotBindings>(
      (ref) => ProgressMediaSnapshotBindings(),
    );

final progressSdkSessionSourceProvider =
    Provider.autoDispose<SupabaseProgressSessionSource?>((ref) {
      if (!ref.watch(progressReadEnabledProvider) ||
          ref.watch(progressRuntimeConfigProvider) == null) {
        return null;
      }
      final source = SupabaseProgressSessionSource(
        ref.watch(supabaseClientProvider),
      );
      ref.onDispose(source.dispose);
      return source;
    });

final progressReadGatewayProvider = Provider.autoDispose<ProgressReadGateway?>((
  ref,
) {
  final config = ref.watch(progressRuntimeConfigProvider);
  final source = ref.watch(progressSdkSessionSourceProvider);
  if (!ref.watch(progressReadEnabledProvider) ||
      config == null ||
      source == null) {
    return null;
  }
  final gateway = SupabaseProgressGateway(
    config: config,
    source: source,
    policy: ref.watch(progressRuntimePolicyProvider),
  );
  ref.onDispose(gateway.dispose);
  return ref.watch(progressMediaSnapshotBindingsProvider).track(gateway);
});

final class _SdkHostSource implements ProgressHostSessionSource {
  _SdkHostSource(this.source);
  final SupabaseProgressSessionSource source;
  @override
  ProgressSessionScope? get scope => source.scope;
  @override
  void addListener(VoidCallback listener) => source.addListener(listener);
  @override
  void removeListener(VoidCallback listener) => source.removeListener(listener);
}

final progressHostSessionSourceProvider =
    Provider.autoDispose<ProgressHostSessionSource?>((ref) {
      final sdk = ref.watch(progressSdkSessionSourceProvider);
      return sdk == null ? null : _SdkHostSource(sdk);
    });

final progressControllerProvider = Provider.autoDispose<ProgressController>((
  ref,
) {
  final controller = ProgressController(
    gateway: ref.watch(progressReadGatewayProvider),
    // Existing supported date extent; never infer account today from device TZ.
    // Adapter completeness/row limits still fail closed for an oversized read.
    initialRange: ProgressRange(
      ProgressDate.parse('1900-01-01'),
      ProgressDate.parse('2100-12-31'),
    ),
    idFactory: newProgressUuid,
  );
  ref.onDispose(controller.dispose);
  return controller;
});

final progressHostBindingProvider = Provider.autoDispose<ProgressHostBinding>((
  ref,
) {
  final controller = ref.watch(progressControllerProvider);
  final source = ref.watch(progressHostSessionSourceProvider);
  final auth = ValueNotifier<AuthSessionState>(
    ref.read(authControllerProvider).session,
  );
  ref.listen(authControllerProvider, (_, next) => auth.value = next.session);
  final host = ProgressHostBinding(
    controller: controller,
    auth: auth,
    source: source,
  );
  ref.onDispose(() {
    host.dispose();
    auth.dispose();
  });
  return host;
});
