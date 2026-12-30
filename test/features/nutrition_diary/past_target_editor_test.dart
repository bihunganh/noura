import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/nutrition_diary/application/daily_goal_provider.dart';
import 'package:noura/features/nutrition_diary/data/past_targets.dart';
import 'package:noura/features/nutrition_diary/presentation/past_target_editor.dart';
import '../../helpers/auth_fakes.dart';

class FakePastTargets extends Fake implements PastTargets {
  int reads = 0;
  bool clash = false;
  final writes = <(String, String, String, int?, int?)>[];
  @override
  Future<List<dynamic>> preview(String owner, String first, String last) async {
    reads++;
    return [1];
  }

  @override
  Future<void> save(
    String owner,
    String first,
    String last,
    List<dynamic> previous,
    int? kcal,
    int? protein,
  ) async {
    expect(previous, [1]);
    if (clash) throw GoalRevisionConflict();
    writes.add((owner, first, last, kcal, protein));
  }
}

void main() {
  late FakePastTargets fake;
  Future<void> tap(WidgetTester tester, String label) async {
    final f = find.text(label);
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester) async {
    fake = FakePastTargets();
    final auth = FakeAuthenticationGateway(
      session: const AuthUserSession(userId: 'A'),
      onboardingComplete: true,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authenticationGatewayProvider.overrideWithValue(auth),
          pastTargetsProvider.overrideWithValue(fake),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (_, ref, child) {
                ref.watch(authControllerProvider);
                return const PastTargetButton(date: '2025-12-31', goal: null);
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, 'Mục tiêu ngày trước');
    expect(find.text('31/12/2025'), findsOneWidget);
  }

  testWidgets(
    'A correction needs confirmation and cancel leaves the plan unchanged',
    (tester) async {
      await open(tester);
      await tester.enterText(find.byType(TextField).first, '2200');
      await tester.enterText(find.byType(TextField).last, '155');
      await tap(tester, 'Lưu cho 1 ngày');
      expect(fake.writes, isEmpty);
      await tap(tester, 'Hủy');
      expect(fake.writes, isEmpty);
      await tap(tester, 'Lưu cho 1 ngày');
      await tap(tester, 'Thay mục tiêu');
      expect(fake.writes, [('A', '2025-12-31', '2025-12-31', 2200, 155)]);
    },
  );
  testWidgets(
    'Invalid input never reaches server and clear is limited to the selected day',
    (tester) async {
      await open(tester);
      await tap(tester, 'Lưu cho 1 ngày');
      expect(fake.reads, 0);
      await tap(tester, 'Bỏ mục tiêu đã bổ sung');
      expect(fake.writes, isEmpty);
      await tap(tester, 'Bỏ bổ sung');
      expect(fake.writes, [('A', '2025-12-31', '2025-12-31', null, null)]);
    },
  );
  testWidgets(
    'Stale range stays open and cannot silently overwrite another device',
    (tester) async {
      await open(tester);
      fake.clash = true;
      await tap(tester, 'Bỏ mục tiêu đã bổ sung');
      await tap(tester, 'Bỏ bổ sung');
      expect(find.textContaining('thiết bị khác'), findsOneWidget);
      expect(fake.writes, isEmpty);
    },
  );
}
