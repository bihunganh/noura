import 'features/progress/data/progress_candidate_http.dart'
    show progressCandidatePostgrestOptions;
import 'features/progress/data/progress_candidate_faults.dart';
import 'dev/progress_candidate_qa_shell.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show FlutterAuthClientOptions;
import 'features/progress/application/progress_runtime_policy.dart';
// Isolated debug bootstrap only. No Auth/device run or gate activation is
// authorized by building this source. Normal main/Food/Workout are unchanged.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'core/config/configuration_required_page.dart';
import 'core/config/supabase_config.dart';
import 'features/progress/application/progress_android_photo_providers.dart';
import 'main.dart' show startNouraApp;

export 'features/progress/application/progress_runtime_policy.dart'
    show progressCandidateAccountStartupApproved;

const progressCandidateAuthOptions = FlutterAuthClientOptions(
  autoRefreshToken: false,
  detectSessionInUri: false,
);

Future<void> main() => startProgressAndroidCandidate();

Future<void> startProgressAndroidCandidate({SupabaseConfig? config}) async {
  WidgetsFlutterBinding.ensureInitialized();
  final selected = config ?? SupabaseConfig.fromEnvironment();
  // Validate before SDK startup, session restoration, or any provider mount.
  if (!kDebugMode ||
      kIsWeb ||
      defaultTargetPlatform != TargetPlatform.android ||
      !selected.isValid ||
      selected.normalizedUrl != progressMediaOrigin) {
    runApp(
      ConfigurationRequiredPage(
        config: selected,
        startupError:
            'Progress DEV candidate requires Android debug and the reviewed DEV project.',
      ),
    );
    return;
  }
  if (!progressCandidateAccountStartupApproved) {
    runApp(
      ConfigurationRequiredPage(
        config: selected,
        startupError:
            'Candidate M3 đóng gate, chưa khởi tạo Auth. '
            'Không cần nhập lại cấu hình.',
      ),
    );
    return;
  }
  final ProgressRuntimePolicy policy;
  try {
    policy = ProgressRuntimePolicy.forAndroidCandidate(selected);
  } catch (_) {
    runApp(
      ConfigurationRequiredPage(
        config: selected,
        startupError: 'Candidate chưa gắn đúng phạm vi tài khoản QA.',
      ),
    );
    return;
  }
  await startNouraApp(
    configOverride: selected,
    progressCandidateLanding: true,
    progressCandidateHttp: policy.newHttpClient(),
    progressCandidateRestOptions: progressCandidatePostgrestOptions,
    authOptionsOverride: progressCandidateAuthOptions,
    progressCandidateWrapper: progressCandidateQaLauncherEnabled
        ? (app) => ProgressCandidateQaShell(child: app)
        : null,
    progressCandidateBindings: ({required config, required client}) =>
        progressAndroidCandidateOverrides(
          config: config,
          client: client,
          policy: policy,
        ),
  );
}
