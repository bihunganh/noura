import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/profile/presentation/nickname_setup_page.dart';

import '../../../helpers/auth_fakes.dart';

void main() {
  late FakeAuthenticationGateway authentication;
  late FakeProfileGateway profile;

  setUp(() {
    authentication = FakeAuthenticationGateway(
      session: const AuthUserSession(userId: 'user-1'),
      profileStatus: OnboardingProfileStatus.nicknameRequired,
    );
    profile = FakeProfileGateway();
  });

  tearDown(() => authentication.dispose());

  Future<void> pumpPage(
    WidgetTester tester, {
    EdgeInsets viewInsets = EdgeInsets.zero,
    double textScale = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authenticationGatewayProvider.overrideWithValue(authentication),
          profileGatewayProvider.overrideWithValue(profile),
          onboardingPersistenceGatewayProvider.overrideWithValue(
            FakeOnboardingPersistenceGateway(),
          ),
        ],
        child: MaterialApp(
          theme: NouraTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              viewInsets: viewInsets,
              textScaler: TextScaler.linear(textScale),
            ),
            child: child!,
          ),
          home: const NicknameSetupPage(mode: NicknameSetupMode.legacyAccount),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows inline validation without attempting persistence', (
    tester,
  ) async {
    await pumpPage(tester);

    await tester.ensureVisible(find.byKey(const Key('nickname-continue')));
    await tester.tap(find.byKey(const Key('nickname-continue')));
    await tester.pump();

    expect(find.text('Hãy nhập tên hiển thị.'), findsOneWidget);
    final field = find.byKey(const Key('nickname-input'));
    await tester.enterText(field, 'M');
    await tester.pumpAndSettle();
    expect(find.text('Tên cần ít nhất 2 ký tự.'), findsOneWidget);
    await tester.enterText(field, 'Minh');
    await tester.pumpAndSettle();
    expect(find.text('Hãy nhập tên hiển thị.'), findsNothing);
    expect(find.text('Tên cần ít nhất 2 ký tự.'), findsNothing);
    expect(profile.calls, 0);
    expect(
      tester.getSize(find.byKey(const Key('nickname-continue'))).height,
      greaterThanOrEqualTo(48),
    );
    expect(
      tester.getSize(find.byKey(const Key('nickname-input'))).height,
      greaterThanOrEqualTo(48),
    );
  });

  testWidgets('remains scrollable above a keyboard inset on a narrow screen', (
    tester,
  ) async {
    await pumpPage(
      tester,
      viewInsets: const EdgeInsets.only(bottom: 280),
      textScale: 2,
    );
    expect(find.text('Bạn muốn được gọi là gì?'), findsOneWidget);
    expect(find.text('Đăng xuất'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('nickname-continue')));
    await tester.pumpAndSettle();

    expect(find.byType(SingleChildScrollView), findsOneWidget);
    expect(find.byKey(const Key('nickname-continue')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
