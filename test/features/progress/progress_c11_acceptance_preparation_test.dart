import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noura/core/config/progress_candidate_qa_targets.dart';
import 'package:noura/dev/progress_candidate_extended_qa_panel.dart';
import 'package:noura/dev/progress_candidate_qa_probes.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_review_projection.dart';
import 'progress_controller_test.dart' as f;

void main() {
  test('C11 mutable targets exclude every retained/quarantined C10 family', () {
    final ids = [
      progressQaNegativePhoto,
      progressQaCopyDestination,
      progressQaMoveDestination,
      ...progressQaQuotaPhotos,
      ...progressQaQuotaDeleteCommands,
      progressQaRacePhoto,
      progressQaRaceDeleteCommand,
    ];
    expect(ids.toSet().length, ids.length);
    expect(
      ids.toSet().intersection({
        progressQaProtectedPhoto,
        'f1871315-f1a0-40de-a1ba-eb6bb25d29d2',
        '6aeb3cf2-0037-4a11-9cb7-7f2429cfa0b0',
        'cc758043-ecc2-4fbb-b167-6f59cdd815ce',
        '80603184-4690-4782-8c67-a313b93c1e8f',
        '231a65be-8811-4e69-aa9f-0204717413fc',
        '5dab73e6-9456-4ca1-86d5-363de8ef0d4f',
      }),
      isEmpty,
    );
    expect(progressQaNegativeDay, '2026-11-22');
    expect(progressQaQuotaDay, '2026-11-21');
    expect(progressQaRaceDay, '2026-11-23');
  });
  test(
    'safe stage diagnostics preserve unknown when send fails without headers',
    () async {
      var calls = 0;
      final probe = ProgressCandidateQaProbe.forSyntheticTests(
        origin: 'http://127.0.0.1:8137',
        token: 'synthetic',
        actorId: '00000000-0000-0000-0000-000000000002',
        isCurrent: () => true,
        inner: MockClient((_) async {
          calls++;
          throw http.ClientException('PRIVATE_TOKEN_MUST_NOT_LEAK');
        }),
      );
      final result = await probe.run(
        probe: ProgressQaNegativeProbe.move,
        ownerId: '00000000-0000-0000-0000-000000000001',
        photoId: progressQaNegativePhoto,
        destinationId: progressQaMoveDestination,
        actorBinding: ProgressQaActorBinding.foreign,
      );
      expect(result, ProgressQaProbeOutcome.unresolved);
      expect(probe.httpStatus, isNull);
      expect(probe.transportStage, ProgressQaTransportStage.sendFailed);
      expect(probe.failureKind, 'clientFailure');
      expect(calls, 1);
      probe.close();
    },
  );
  test(
    '15s timeout stays unknown, one SDK attempt, no fabricated denial or retry',
    () async {
      var calls = 0;
      final response = Completer<http.Response>();
      final probe = ProgressCandidateQaProbe.forSyntheticTests(
        origin: 'http://127.0.0.1:8137',
        token: 'synthetic',
        actorId: '00000000-0000-0000-0000-000000000002',
        isCurrent: () => true,
        inner: MockClient((_) {
          calls++;
          return response.future;
        }),
      );
      final task = probe.run(
        probe: ProgressQaNegativeProbe.move,
        ownerId: '00000000-0000-0000-0000-000000000001',
        photoId: progressQaNegativePhoto,
        destinationId: progressQaMoveDestination,
        actorBinding: ProgressQaActorBinding.foreign,
      );
      expect(
        await task.timeout(const Duration(seconds: 25)),
        ProgressQaProbeOutcome.unresolved,
      );
      expect(probe.transportStage, ProgressQaTransportStage.sendStarted);
      expect(probe.failureKind, 'timeout');
      expect(calls, 1);
      response.complete(http.Response('{}', 400));
      await Future<void>.delayed(Duration.zero);
      probe.close();
    },
  );
  test(
    'QA Review witness is current saved state only and hides immediately on scope revocation',
    () async {
      var current = true;
      final scope = ProgressSessionScope(
        ownerId: 'A',
        isCurrent: () => current,
      );
      final gateway = f.Gateway((s, r) async => f.result(s, r));
      final controller = ProgressController(
        gateway: gateway,
        initialRange: f.range,
        idFactory: () => 'new',
        clock: () => f.now,
      );
      await controller.bind(scope);
      controller.compareDates(f.d('2026-12-01'), f.d('2026-12-06'));
      final qa = ProgressExtendedQaSession();
      final reads = gateway.calls;
      qa.projection = ProgressReviewProjection.capture(
        controller: controller,
        currentScope: () => scope,
      );
      expect(qa.projectionJson, contains('"weight_delta_hundredths_kg": 100'));
      expect(gateway.calls, reads);
      current = false;
      expect(qa.projectionJson, isNull);
      qa.dispose();
      controller.dispose();
    },
  );
}
