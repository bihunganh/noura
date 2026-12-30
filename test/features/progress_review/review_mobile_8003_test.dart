import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/progress/application/progress_host_providers.dart';
import 'package:noura/features/progress_review/application/review_providers.dart';
import 'package:noura/features/progress_review/domain/progress_review.dart';
import 'package:noura/features/progress_review/presentation/review_route.dart';

import '../../helpers/auth_fakes.dart';
import '../../helpers/m6_capture.dart';
import 'review_app_host_test.dart' show AppFixture, ReviewSeed;

void main() {
  testWidgets(
    'Mobile Review shows nutrition and workout totals for the selected period',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await loadM6Fonts();
      final fixture = AppFixture(0)..includeCalendar = true;
      addTearDown(fixture.host.dispose);
      final seed = ReviewSeed(fixture);
      addTearDown(seed.dispose);
      final auth = FakeAuthenticationGateway(
        session: AuthUserSession(userId: fixture.owner),
        onboardingComplete: true,
      );
      addTearDown(auth.dispose);
      final loaded = fixture.host.select(
        ReviewSelection(
          owner: fixture.owner,
          range: fixture.source.selection.range,
        ),
      );
      await tester.pump();
      await loaded;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authenticationGatewayProvider.overrideWithValue(auth),
            onboardingPersistenceGatewayProvider.overrideWithValue(
              FakeOnboardingPersistenceGateway(),
            ),
            progressHostSessionSourceProvider.overrideWithValue(seed),
            progressReadGatewayProvider.overrideWithValue(seed),
            reviewAppHostProvider.overrideWithValue(fixture.host),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: NouraTheme.light,
            home: const ReviewRoute(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Ngày ghi bữa ăn'), findsOneWidget);
      expect(find.text('Buổi hoàn thành'), findsOneWidget);
      expect(find.byTooltip('Tải lại tổng kết'), findsOneWidget);
      expect(find.textContaining(fixture.owner), findsNothing);
      await captureM6(tester, 'review');
      await tester.tap(find.text('Hỏi về giai đoạn này'));
      await tester.pumpAndSettle();
      expect(find.text('Trợ lý NOURA'), findsOneWidget);
      await captureM6(tester, 'review-assistant');
      await tester.tap(find.byIcon(Icons.close).first);
      await tester.pumpAndSettle();
      final list = find
          .descendant(
            of: find.byType(ListView).first,
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('Tập luyện'),
        180,
        scrollable: list,
      );
      await tester.ensureVisible(find.text('Tập luyện'));
      await tester.pumpAndSettle();
      await Scrollable.ensureVisible(
        tester.element(find.text('Tập luyện')),
        alignment: 0.08,
      );
      await tester.pumpAndSettle();
      await captureM6(tester, 'review-compare');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
