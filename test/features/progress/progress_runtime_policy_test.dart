import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noura/features/progress/data/progress_candidate_http.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/config/supabase_config.dart';
import 'package:noura/features/progress/application/progress_runtime_policy.dart';
import 'package:noura/features/progress/data/progress_direct_photo_gateway.dart';
import 'package:noura/features/progress/data/progress_native_photo_picker.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const config = SupabaseConfig(
    url: progressMediaOrigin,
    publishableKey: 'sb_publishable_SYNTHETIC',
  );
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test(
    'candidate binding allows only known reads and A mutations, preserving shared budget',
    () async {
      const a = '00000000-0000-0000-0000-000000000001';
      const b = '00000000-0000-0000-0000-000000000002';
      const c = '00000000-0000-0000-0000-000000000003';
      const origin = 'http://127.0.0.1:19999';
      final budget = ProgressCandidateRequestBudget.forSyntheticTests(
        origin: origin,
        elapsed: () => Duration.zero,
      );
      final template = ProgressRuntimePolicy.forSyntheticTests(
        origin,
        ownerA: a,
        ownerB: b,
        requestBudget: budget,
      );
      expect(template.writes, isFalse);
      final actorA = template.bindCandidateOwner(a),
          actorB = template.bindCandidateOwner(b),
          other = template.bindCandidateOwner(c);
      expect(actorA.allowsWritesTo(origin), isTrue);
      expect(actorA.allowsMutationOwner(b), isFalse);
      expect(actorB.writes, isFalse);
      expect(actorB.allowsReadOwner(b), isTrue);
      expect(actorB.allowsQaProbe, isTrue);
      expect(other.writes, isFalse);
      expect(other.allowsReadOwner(c), isFalse);
      expect(other.allowsQaProbe, isFalse);
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(
        actorA.waitsForIssuedTime,
        const bool.fromEnvironment('NOURA_PROGRESS_CANDIDATE_WAIT_FOR_ISSUE'),
      );
      expect(const ProgressRuntimePolicy.closed().waitsForIssuedTime, isFalse);
      expect(
        ProgressRuntimePolicy.forSyntheticTests(origin).waitsForIssuedTime,
        isFalse,
      );
      expect(identical(actorA.requestBudget, actorB.requestBudget), isTrue);
      final client = budget.wrap(
        MockClient((r) async => http.Response('{}', 200, request: r)),
      );
      await client.post(
        Uri.parse('$origin/rest/v1/rpc/read_progress_snapshot'),
      );
      expect(template.bindCandidateOwner(a).requestBudget!.forwarded, 1);
      client.close();
    },
  );

  test(
    'unbound, duplicate or invalid QA actor IDs are rejected before SDK composition',
    () {
      const a = '00000000-0000-0000-0000-000000000001';
      for (final pair in [(a, a), (a, ''), ('bad-id', a)]) {
        expect(
          () => ProgressRuntimePolicy.forSyntheticTests(
            'http://127.0.0.1',
            ownerA: pair.$1,
            ownerB: pair.$2,
          ),
          throwsStateError,
        );
      }
    },
  );

  test('normal app policy and all compile opt-ins stay closed', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final normal = c.read(progressRuntimePolicyProvider);
    expect(normal.reads, isFalse);
    expect(normal.writes, isFalse);
    expect(normal.native, isFalse);
    expect(normal.waitsForIssuedTime, isFalse);
    expect(progressCandidateAccountStartupApproved, isFalse);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final candidate = ProgressRuntimePolicy.forAndroidCandidate(config);
    expect(candidate.reads, isFalse);
    expect(candidate.writes, isFalse);
    expect(candidate.native, isFalse);
    expect(candidate.waitsForIssuedTime, isFalse);
    final picker = NativeProgressPhotoPicker(policy: candidate);
    expect(picker.isEnabled, isFalse);
    picker.dispose();
  });

  test('candidate policy rejects other platforms and foreign origin', () {
    for (final platform in TargetPlatform.values) {
      debugDefaultTargetPlatformOverride = platform;
      if (platform != TargetPlatform.android) {
        expect(
          () => ProgressRuntimePolicy.forAndroidCandidate(config),
          throwsStateError,
        );
      }
    }
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(
      () => ProgressRuntimePolicy.forAndroidCandidate(
        const SupabaseConfig(
          url: 'https://synthetic.invalid',
          publishableKey: 'sb_publishable_SYNTHETIC',
        ),
      ),
      throwsStateError,
    );
  });

  test(
    'synthetic positive capability is exact loopback and cannot enable native/DEV',
    () {
      final policy = ProgressRuntimePolicy.forSyntheticTests(
        'http://127.0.0.1:19999',
      );
      expect(policy.allowsWritesTo('http://127.0.0.1:19999'), isTrue);
      expect(policy.allowsWritesTo(progressMediaOrigin), isFalse);
      expect(policy.allowsWritesTo('http://127.0.0.1:19998'), isFalse);
      expect(policy.native, isFalse);
      for (final origin in [
        progressMediaOrigin,
        'https://127.0.0.1',
        'http://127.0.0.1/path',
        'http://u@127.0.0.1',
        'http://127.0.0.1?q=x',
      ]) {
        expect(
          () => ProgressRuntimePolicy.forSyntheticTests(origin),
          throwsStateError,
        );
      }
    },
  );

  test(
    'normal direct gateway remains closed before IO despite configured origin',
    () {
      final gateway = ProgressDirectPhotoGateway(
        backend: progressMediaOrigin,
        io: _NeverIo(),
        currentScope: () => null,
      );
      expect(gateway.isEnabled, isFalse);
      gateway.dispose();
    },
  );
}

class _NeverIo implements ProgressDirectPhotoIo {
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #dispose) return null;
    throw StateError('NO_IO_ALLOWED');
  }
}
