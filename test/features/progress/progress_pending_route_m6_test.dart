import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_draft_submission.dart';
import 'package:noura/features/progress/application/progress_host_binding.dart';
import 'package:noura/features/progress/application/progress_host_providers.dart';
import 'package:noura/features/progress/application/progress_pending.dart';
import 'package:noura/features/progress/application/progress_submission_providers.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress/presentation/progress_page.dart';
import 'package:noura/features/progress/presentation/widgets/progress_confirmation_section.dart';
import 'package:noura/features/progress/presentation/widgets/progress_pending_recovery_section.dart';

import 'progress_confirmation_section_review_test.dart' show SyntheticStore;
import 'progress_draft_submission_test.dart' show ProductGateway;
import 'progress_sdk_fixtures.dart';

class _Auth extends AuthController {
  @override
  AuthViewState build() => const AuthViewState(
    session: AuthSessionState(
      status: AuthStatus.signedInComplete,
      userId: sdkOwner,
    ),
  );
}

class _Source extends ChangeNotifier implements ProgressHostSessionSource {
  @override
  final ProgressSessionScope scope = ProgressSessionScope(
    ownerId: sdkOwner,
    isCurrent: () => true,
  );
}

void main() {
  for (final manual in [true, false]) {
    testWidgets(
      'Pending recovery prefers the manual writer when enabled · $manual',
      (tester) async {
        final source = _Source();
        final main = ProductGateway(), assistant = ProductGateway();
        final store = SyntheticStore();
        final command = manual
            ? sdkCommand(
                data: {
                  'id': sdkRow,
                  'date': '2026-12-06',
                  'weight_kg': null,
                  'waist_cm': '78.00',
                },
              )
            : sdkCommand();
        store.row = ProgressPendingCommand(
          backend: main.backend,
          ownerId: sdkOwner,
          command: command,
          expectedTarget: main.target(source.scope, command),
        );
        final controller = ProgressController(
          gateway: main,
          initialRange: ProgressRange(
            ProgressDate.parse('2026-12-01'),
            ProgressDate.parse('2026-12-06'),
          ),
          clock: () => main.now,
          idFactory: () => throw StateError('No new record'),
        );
        ProgressDraftSubmission flow(ProductGateway gateway) =>
            ProgressDraftSubmission.forTesting(
              controller: controller,
              gateway: gateway,
              pending: ProgressPendingCoordinator(
                gateway: gateway,
                store: store,
              ),
              currentScope: () => source.scope,
              calendarFor: (s) async => gateway.calendar(s),
              commandKey: () => throw StateError('No new command'),
              clock: () => gateway.now,
            );
        final manualFlow = flow(main), assistantFlow = flow(assistant);
        addTearDown(() {
          manualFlow.dispose();
          assistantFlow.dispose();
          controller.dispose();
          source.dispose();
        });
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authControllerProvider.overrideWith(_Auth.new),
              progressControllerProvider.overrideWithValue(controller),
              progressHostSessionSourceProvider.overrideWithValue(source),
              if (manual)
                progressDraftSubmissionProvider.overrideWithValue(manualFlow),
              assistantWeightSubmissionProvider.overrideWithValue(
                assistantFlow,
              ),
            ],
            child: const MaterialApp(home: ProgressPage()),
          ),
        );
        await tester.pumpAndSettle();
        final section = tester.widget<ProgressPendingRecoverySection>(
          find.byType(ProgressPendingRecoverySection),
        );
        expect(section.submission, same(manual ? manualFlow : assistantFlow));
        final confirmation = tester.widget<ProgressConfirmationSection>(
          find.byType(ProgressConfirmationSection),
        );
        expect(confirmation.submission.isEnabled, manual);
        final review = await section.submission.prepareRecovery();
        expect(review.canConfirm, isTrue);
        expect(review.summary, contains(manual ? '78.00 cm' : '70.00 kg'));
        expect(main.lookups, manual ? 1 : 0);
        expect(assistant.lookups, manual ? 0 : 1);
        expect(main.executes + assistant.executes, 0);
        expect(store.row?.command.key, sdkKey);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
