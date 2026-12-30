import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_private_media_controller.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress/presentation/widgets/progress_private_photo_panel.dart';

// Independent Codex review: no image bytes, network, credentials or SDK client.
class _NoReads implements ProgressPrivateMediaGateway {
  int calls = 0;
  @override
  Future<ProgressMediaPayload> read(
    ProgressSessionScope s,
    ProgressPhoto p,
  ) async {
    calls++;
    throw StateError('Review fixture must not dispatch media reads.');
  }
}

ProgressSessionScope _scope(String owner) =>
    ProgressSessionScope(ownerId: owner, isCurrent: () => true);

ProgressSnapshot _snapshot(String owner, String prefix, {bool later = false}) =>
    ProgressSnapshot(
      ownerId: owner,
      range: ProgressRange(
        ProgressDate.parse('2026-12-01'),
        ProgressDate.parse('2026-12-12'),
      ),
      revision: 'review-$prefix',
      phases: [],
      metrics: [],
      photos: [
        for (var i = 0; i < 2; i++)
          ProgressPhoto(
            id: '$prefix-${i + 1}',
            ownerId: owner,
            date: ProgressDate.parse(
              later ? '2026-12-0${7 + i}' : '2026-12-0${1 + i}',
            ),
            version: 1,
            state: ProgressPhotoState.ready,
          ),
      ],
    );

Widget _app(ProgressPrivateMediaController controller) => MaterialApp(
  theme: NouraTheme.light,
  home: Scaffold(body: ProgressPrivatePhotoPanel(controller: controller)),
);

Future<void> _openFirstMenu(WidgetTester tester) async {
  final field = find.descendant(
    of: find.byKey(ProgressPrivatePhotoPanel.firstPhotoDropdownKey),
    matching: find.byType(DropdownButton<String>),
  );
  await tester.tap(field);
  await tester.pumpAndSettle();
  expect(
    find.byKey(ProgressPrivatePhotoPanel.choiceKey('private-old-photo-1')),
    findsOneWidget,
  );
}

void main() {
  for (final sameOwner in [false, true]) {
    testWidgets(
      'open photo menu must discard old metadata on ${sameOwner ? 'same-owner new session' : 'A to B session'}',
      (tester) async {
        final gateway = _NoReads();
        final controller = ProgressPrivateMediaController(gateway: gateway)
          ..bind(_scope('A'), _snapshot('A', 'private-old-photo'));
        try {
          await tester.pumpWidget(_app(controller));
          await _openFirstMenu(tester);
          final owner = sameOwner ? 'A' : 'B';
          controller.bind(
            _scope(owner),
            _snapshot(owner, 'replacement-photo', later: true),
          );
          await tester.pumpAndSettle();
          expect(gateway.calls, 0);
          // Callback rejection alone is insufficient: the old private menu
          // contents must no longer remain visible above the replacement UI.
          expect(
            find.byKey(
              ProgressPrivatePhotoPanel.choiceKey('private-old-photo-1'),
            ),
            findsNothing,
          );
          expect(
            find.byKey(
              ProgressPrivatePhotoPanel.choiceKey('private-old-photo-2'),
            ),
            findsNothing,
          );
          final first = tester.widget<DropdownButton<String>>(
            find.descendant(
              of: find.byKey(ProgressPrivatePhotoPanel.firstPhotoDropdownKey),
              matching: find.byType(DropdownButton<String>),
            ),
          );
          expect(first.value, isNull);
          await tester.tap(
            find.descendant(
              of: find.byKey(ProgressPrivatePhotoPanel.firstPhotoDropdownKey),
              matching: find.byType(DropdownButton<String>),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(
              ProgressPrivatePhotoPanel.choiceKey('replacement-photo-1'),
            ),
            findsOneWidget,
          );
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          controller.dispose();
        }
      },
    );
  }

  testWidgets('open photo menu must be removed when controller is replaced', (
    tester,
  ) async {
    final gateway = _NoReads();
    final old = ProgressPrivateMediaController(gateway: gateway)
      ..bind(_scope('A'), _snapshot('A', 'private-old-photo'));
    final replacement = ProgressPrivateMediaController(gateway: gateway)
      ..bind(_scope('B'), _snapshot('B', 'replacement-photo', later: true));
    try {
      await tester.pumpWidget(_app(old));
      await _openFirstMenu(tester);
      await tester.pumpWidget(_app(replacement));
      await tester.pumpAndSettle();
      expect(gateway.calls, 0);
      expect(
        find.byKey(ProgressPrivatePhotoPanel.choiceKey('private-old-photo-1')),
        findsNothing,
      );
      expect(
        find.byKey(ProgressPrivatePhotoPanel.choiceKey('private-old-photo-2')),
        findsNothing,
      );
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      old.dispose();
      replacement.dispose();
    }
  });

  testWidgets('session replacement must preserve an unrelated app dialog', (
    tester,
  ) async {
    final gateway = _NoReads();
    final controller = ProgressPrivateMediaController(gateway: gateway)
      ..bind(_scope('A'), _snapshot('A', 'private-old-photo'));
    try {
      await tester.pumpWidget(_app(controller));
      unawaited(
        showDialog<void>(
          context: tester.element(find.byType(ProgressPrivatePhotoPanel)),
          builder: (_) =>
              const AlertDialog(content: Text('Unrelated app dialog')),
        ),
      );
      await tester.pumpAndSettle();
      controller.bind(
        _scope('B'),
        _snapshot('B', 'replacement-photo', later: true),
      );
      await tester.pumpAndSettle();
      expect(find.text('Unrelated app dialog'), findsOneWidget);
      expect(gateway.calls, 0);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    }
  });
}
