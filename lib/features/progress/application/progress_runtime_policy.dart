import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/m6_dev_build.dart';
import '../../../core/config/supabase_config.dart';
import '../../../core/config/progress_dev_origin.dart';
import '../data/progress_candidate_http.dart';
import 'package:http/http.dart' as http;
export '../../../core/config/progress_dev_origin.dart' show progressMediaOrigin;

const progressCandidateAccountStartupApproved = bool.fromEnvironment(
  'NOURA_PROGRESS_CANDIDATE_START_AUTH',
  defaultValue: false,
);

/// Immutable, origin-bound opt-ins. Normal app never installs candidate policy.
/// Flags do not grant operational permission or activate the backend runtime.
final class ProgressRuntimePolicy {
  const ProgressRuntimePolicy.closed()
    : backend = '',
      assistantWeightOnly = false,
      manualRecordsOnly = false,
      privatePhotosOnly = false,
      reads = false,
      _writeOptIn = false,
      _nativeOptIn = false,
      _ownerA = null,
      _ownerB = null,
      _boundOwner = null,
      requestBudget = null;
  const ProgressRuntimePolicy._(
    this.backend,
    this.reads,
    this._writeOptIn,
    this._nativeOptIn,
    this.requestBudget,
    this._ownerA,
    this._ownerB,
    this._boundOwner, {
    this.assistantWeightOnly = false,
    this.manualRecordsOnly = false,
    this.privatePhotosOnly = false,
  });

  /// Private to the assistant submission provider. Never override the
  /// general progress policy (which also controls media and phase writers).
  factory ProgressRuntimePolicy.forAssistantWeight(
    SupabaseConfig config,
    String owner,
  ) {
    if (!m6DevBuild ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android ||
        !config.isValid ||
        config.normalizedUrl != progressMediaOrigin ||
        !RegExp(
          r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$',
        ).hasMatch(owner)) {
      throw StateError('Assistant weight binding unavailable.');
    }
    return ProgressRuntimePolicy._(
      progressMediaOrigin,
      true,
      true,
      false,
      null,
      owner,
      null,
      owner,
      assistantWeightOnly: true,
    );
  }

  /// Only the enrolled M5 host can install this policy. The backend independently
  /// verifies every write. Storage operations still require their own gates.
  factory ProgressRuntimePolicy.integrated(
    SupabaseConfig config,
    String owner,
  ) {
    if (!const bool.fromEnvironment('NOURA_M5_RECORDS') ||
        !m6DevBuild ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android ||
        !config.isValid ||
        config.normalizedUrl != progressMediaOrigin ||
        !RegExp(
          r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$',
        ).hasMatch(owner)) {
      throw StateError('Progress integration unavailable');
    }
    return ProgressRuntimePolicy._(
      progressMediaOrigin,
      true,
      true,
      true,
      null,
      owner,
      null,
      owner,
    );
  }

  /// Separate M6 DEV opt-in for manual private photo actions. The host supplies
  /// its verified, completed profile owner. No pilot, candidate or RPC authority
  /// for phase, metric, assistant or QA operations is implied.
  factory ProgressRuntimePolicy.forM6PrivatePhotos(
    SupabaseConfig config,
    String? owner,
  ) {
    if (!const bool.fromEnvironment('NOURA_M6_PRIVATE_PHOTOS') ||
        !const bool.fromEnvironment('NOURA_M6_MANUAL_LOG') ||
        !const bool.fromEnvironment('NOURA_M5_RECORDS') ||
        owner == null ||
        !m6DevBuild ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android ||
        !config.isValid ||
        config.normalizedUrl != progressMediaOrigin ||
        !RegExp(
          r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$',
        ).hasMatch(owner)) {
      return const ProgressRuntimePolicy.closed();
    }
    return ProgressRuntimePolicy._(
      progressMediaOrigin,
      true,
      true,
      true,
      null,
      owner,
      null,
      owner,
      privatePhotosOnly: true,
    );
  }

  final bool privatePhotosOnly;
  final bool manualRecordsOnly;
  // Bound to a single session owner. This policy is used only by the
  // phase/metrics command gateway, never by the shared media providers.
  factory ProgressRuntimePolicy.forManualRecords(
    SupabaseConfig config,
    String owner,
  ) {
    final validated = ProgressRuntimePolicy.forAssistantWeight(config, owner);
    return ProgressRuntimePolicy._(
      validated.backend,
      true,
      true,
      false,
      null,
      owner,
      null,
      owner,
      manualRecordsOnly: true,
    );
  }

  final bool assistantWeightOnly;

  bool allowsCommand(String operation, Map<String, dynamic> data) =>
      privatePhotosOnly
      ? false
      : manualRecordsOnly
      ? const {
          'preference_set',
          'metric_create',
          'metric_patch',
          'metric_delete',
          'metric_restore',
          'phase_create',
          'phase_patch',
          'phase_delete',
          'phase_restore',
        }.contains(operation)
      : !assistantWeightOnly ||
            ((operation == 'metric_create' || operation == 'metric_patch') &&
                data['weight_kg'] != null &&
                (operation != 'metric_create' || data['waist_cm'] == null));

  factory ProgressRuntimePolicy.forAndroidCandidate(SupabaseConfig config) {
    if (!kDebugMode ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android ||
        !config.isValid ||
        config.normalizedUrl != progressMediaOrigin) {
      throw StateError('Progress candidate policy unavailable.');
    }
    const a = String.fromEnvironment('NOURA_PROGRESS_CANDIDATE_OWNER_A');
    const b = String.fromEnvironment('NOURA_PROGRESS_CANDIDATE_OWNER_B');
    if (progressCandidateAccountStartupApproved) _checkActors(a, b);
    final read =
        progressCandidateAccountStartupApproved &&
        const bool.fromEnvironment(
          'NOURA_PROGRESS_CANDIDATE_READ',
          defaultValue: false,
        );
    final write =
        read &&
        const bool.fromEnvironment(
          'NOURA_PROGRESS_CANDIDATE_WRITE',
          defaultValue: false,
        );
    final native =
        write &&
        const bool.fromEnvironment(
          'NOURA_PROGRESS_CANDIDATE_NATIVE',
          defaultValue: false,
        );
    return ProgressRuntimePolicy._(
      progressMediaOrigin,
      read,
      write,
      native,
      progressCandidateAccountStartupApproved
          ? ProgressCandidateRequestBudget.forCandidate()
          : null,
      progressCandidateAccountStartupApproved ? a : null,
      progressCandidateAccountStartupApproved ? b : null,
      null,
    );
  }

  /// Synthetic positive-path tests cannot confer authority to HTTPS/DEV.
  @visibleForTesting
  factory ProgressRuntimePolicy.forSyntheticTests(
    String backend, {
    String? ownerA,
    String? ownerB,
    ProgressCandidateRequestBudget? requestBudget,
  }) {
    final u = Uri.parse(backend);
    if (!kDebugMode ||
        u.scheme != 'http' ||
        !{'127.0.0.1', '::1'}.contains(u.host) ||
        u.userInfo.isNotEmpty ||
        u.path.isNotEmpty ||
        u.hasQuery ||
        u.hasFragment) {
      throw StateError('Synthetic policy requires loopback.');
    }
    if (ownerA != null || ownerB != null) {
      _checkActors(ownerA ?? '', ownerB ?? '');
    }
    if (requestBudget != null && requestBudget.origin != backend) {
      throw StateError('Synthetic budget origin mismatch.');
    }
    return ProgressRuntimePolicy._(
      backend,
      true,
      true,
      false,
      requestBudget,
      ownerA,
      ownerB,
      null,
    );
  }
  final ProgressCandidateRequestBudget? requestBudget;
  http.Client? newHttpClient() => requestBudget?.wrap(http.Client());
  final String backend;
  final bool reads;
  final bool _writeOptIn, _nativeOptIn;
  final String? _ownerA, _ownerB, _boundOwner;
  bool get actorBindingRequired => _ownerA != null;
  bool allowsReadOwner(String owner) =>
      !actorBindingRequired || owner == _ownerA || owner == _ownerB;
  bool allowsMutationOwner(String owner) =>
      !actorBindingRequired || (owner == _ownerA && _boundOwner == _ownerA);
  bool get writes =>
      _writeOptIn && (!actorBindingRequired || _boundOwner == _ownerA);
  bool get native => _nativeOptIn && writes;
  bool get allowsQaProbe =>
      !privatePhotosOnly &&
      !const bool.fromEnvironment('NOURA_M5_RECORDS') &&
      !manualRecordsOnly &&
      !assistantWeightOnly &&
      reads &&
      _writeOptIn &&
      (!actorBindingRequired ||
          _boundOwner == null ||
          allowsReadOwner(_boundOwner));

  /// Candidate-only opt-in. Waiting never grants a future-issued allowance.
  bool get waitsForIssuedTime =>
      !privatePhotosOnly &&
      !manualRecordsOnly &&
      !assistantWeightOnly &&
      reads &&
      actorBindingRequired &&
      kDebugMode &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      const bool.fromEnvironment(
        'NOURA_PROGRESS_CANDIDATE_WAIT_FOR_ISSUE',
        defaultValue: false,
      );
  ProgressRuntimePolicy bindCandidateOwner(String? owner) =>
      !actorBindingRequired
      ? this
      : ProgressRuntimePolicy._(
          backend,
          reads,
          _writeOptIn,
          _nativeOptIn,
          requestBudget,
          _ownerA,
          _ownerB,
          owner,
          assistantWeightOnly: assistantWeightOnly,
          manualRecordsOnly: manualRecordsOnly,
          privatePhotosOnly: privatePhotosOnly,
        );
  static void _checkActors(String a, String b) {
    final uuid = RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$');
    if (!uuid.hasMatch(a) || !uuid.hasMatch(b) || a == b) {
      throw StateError('Candidate QA actor binding unavailable.');
    }
  }

  bool allowsWritesTo(String origin) => writes && origin == backend;
}

/// Existing M3/M5 hosts keep their own policy. M6 overrides only this provider
/// to avoid expanding the privileges of metrics, phases, AI and QA.
final progressPhotoPolicyProvider = Provider<ProgressRuntimePolicy>(
  (ref) => ref.watch(progressRuntimePolicyProvider),
);

final progressRuntimePolicyProvider = Provider<ProgressRuntimePolicy>(
  (ref) => const ProgressRuntimePolicy.closed(),
);
