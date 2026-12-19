import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_private_media_controller.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress/presentation/widgets/progress_photo_grid.dart';
import 'package:noura/features/progress/presentation/widgets/progress_private_photo_panel.dart';
import 'package:noura/features/progress/presentation/widgets/progress_milestone_comparison.dart';

import 'progress_controller_test.dart' as fake;

final _jpeg = base64Decode(
  jsonDecode(
    File('test/fixtures/progress_private_media_ui_v01.json').readAsStringSync(),
  )['images'][0]['base64_jpeg'],
);
final _scope = ProgressSessionScope(ownerId: 'A', isCurrent: () => true);
final _range = ProgressRange(fake.d('2026-08-01'), fake.d('2026-12-12'));

ProgressSnapshot _snapshot(int count, {bool metrics = false}) =>
    ProgressSnapshot(
      ownerId: 'A',
      range: _range,
      revision: 'r1',
      phases: [],
      metrics: metrics ? fake.result(_scope, _range).snapshot.metrics : [],
      photos: [
        for (var i = 0; i < count; i++)
          ProgressPhoto(
            id: 'mock-$i',
            ownerId: 'A',
            date: fake.d(
              DateTime.utc(2026, 12, 6 - i).toIso8601String().substring(0, 10),
            ),
            state: ProgressPhotoState.ready,
            version: 1,
          ),
      ],
    );

class _Gateway implements ProgressPrivateMediaGateway {
  int calls = 0, active = 0, peak = 0;
  Completer<void>? gate;
  @override
  Future<ProgressMediaPayload> read(
    ProgressSessionScope scope,
    ProgressPhoto photo,
  ) async {
    calls++;
    active++;
    if (active > peak) peak = active;
    await gate?.future;
    active--;
    return ProgressMediaPayload(
      ownerId: scope.ownerId,
      photoId: photo.id,
      version: 1,
      jpegBytes: _jpeg,
      validFor: const Duration(seconds: 30),
    );
  }
}

Widget _app(Widget child) => MaterialApp(
  theme: NouraTheme.light,
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

void main() {
  testWidgets(
    'Same-day photo ordinals stay readable at 200% in a narrow album',
    (tester) async {
      tester.view.physicalSize = const Size(320, 740);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final fixture = _snapshot(1).photos.single;
      const caption = '06/12/2026 · Ảnh 2';
      await tester.pumpWidget(
        _app(
          Center(
            child: SizedBox(
              width: 120,
              height: 142,
              child: ProgressPhotoTile(
                photo: fixture,
                label: caption,
                media: null,
                onTap: () {},
              ),
            ),
          ),
        ),
      );
      final label = find.text('06/12/2026\nẢnh 2');
      expect(find.bySemanticsLabel(caption), findsOneWidget);
      final rendered = tester.renderObject<RenderParagraph>(label);
      expect(rendered.didExceedMaxLines, isFalse);
      final fitted = find.descendant(
        of: find.byType(ProgressPhotoTile),
        matching: find.byType(FittedBox),
      );
      expect(tester.getRect(fitted).height, lessThanOrEqualTo(72));
      expect(tester.getRect(fitted).width, lessThanOrEqualTo(120));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Rendered preview is revoked on pause and does not reopen on resume',
    (tester) async {
      final gateway = _Gateway();
      final media = ProgressPrivateMediaController(gateway: gateway)
        ..bind(_scope, _snapshot(1));
      addTearDown(media.dispose);
      await tester.pumpWidget(
        _app(ProgressPrivatePhotoPanel(controller: media, onCompare: (_) {})),
      );
      await tester.tap(find.byKey(const Key('progress-show-thumbnails')));
      await tester.pump();
      for (var i = 0; i < 25 && find.byType(RawImage).evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(find.byType(RawImage), findsOneWidget);
      media.setForeground(false);
      media.setForeground(true);
      await tester.pumpAndSettle();
      expect(find.byType(RawImage), findsNothing);
      expect(gateway.calls, 1);
    },
  );
  for (final count in [0, 1, 2, 6, 10, 50, 100]) {
    testWidgets(
      'Gallery $count private entries, bounded main panel, lazy on open',
      (tester) async {
        tester.view.physicalSize = const Size(360, 740);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final gateway = _Gateway()..gate = Completer();
        final media = ProgressPrivateMediaController(gateway: gateway)
          ..bind(_scope, _snapshot(count));
        addTearDown(media.dispose);
        await tester.pumpWidget(
          _app(ProgressPrivatePhotoPanel(controller: media, onCompare: (_) {})),
        );
        expect(gateway.calls, 0);
        expect(
          find.byType(ProgressPhotoTile),
          findsNWidgets(count.clamp(0, 6)),
        );
        if (count == 0) {
          expect(
            find.byKey(ProgressPrivatePhotoPanel.emptyKey),
            findsOneWidget,
          );
          return;
        }
        await tester.tap(find.text('Xem tất cả ($count)'));
        await tester.pump();
        await tester.pump();
        expect(gateway.peak, lessThanOrEqualTo(2));
        expect(gateway.calls, count.clamp(0, 2));
        expect(
          find.byKey(const ValueKey('progress-grid-photo:mock-0')),
          findsOneWidget,
        );
        if (count >= 50) {
          expect(
            find.byKey(ValueKey('progress-grid-photo:mock-${count - 1}')),
            findsNothing,
          );
          await tester.drag(find.byType(ListView), const Offset(-135, 0));
          await tester.pump(const Duration(milliseconds: 300));
          await tester.ensureVisible(find.text('Tháng 11/2026'));
          await tester.pump();
          await tester.tap(find.text('Tháng 11/2026'));
          await tester.pump();
          expect(
            find.byKey(const ValueKey('progress-grid-photo:mock-0')),
            findsNothing,
          );
          expect(
            find.byKey(const ValueKey('progress-grid-photo:mock-6')),
            findsOneWidget,
          );
        }
        media.bind(null, null);
        await tester.pump();
        gateway.gate!.complete();
        await tester.pumpAndSettle();
        expect(find.byType(ProgressPhotoGrid), findsNothing);
        expect(find.byType(ProgressPhotoTile), findsNothing);
        expect(gateway.calls, lessThanOrEqualTo(2));
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets('Comparison spans both selectors without sideways scrolling', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final gateway = _Gateway()..gate = Completer();
    final snapshot = _snapshot(4, metrics: true);
    final media = ProgressPrivateMediaController(gateway: gateway)
      ..bind(_scope, snapshot);
    final progress = ProgressController(
      gateway: fake.Gateway(
        (s, r) async => ProgressReadResult(scope: s, snapshot: snapshot),
      ),
      initialRange: _range,
      idFactory: () => throw StateError('read only'),
    );
    addTearDown(media.dispose);
    addTearDown(progress.dispose);
    await progress.bind(_scope);
    for (final (width, scale) in [
      (600.0, 1.0),
      (390.0, 1.0),
      (360.0, 1.0),
      (320.0, 1.6),
      (320.0, 2.0),
    ]) {
      tester.view.physicalSize = Size(width, 900);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      await tester.pumpWidget(
        _app(
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: ProgressMilestoneComparison(
              controller: progress,
              media: media,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final result = find.byKey(const Key('progress-local-comparison-result'));
      final area = tester.getRect(result);
      expect(
        area.left,
        tester
            .getRect(find.byKey(const Key('progress-local-compare-first-date')))
            .left,
      );
      expect(
        area.right,
        tester
            .getRect(
              find.byKey(const Key('progress-local-compare-second-date')),
            )
            .right,
      );
      expect(
        find.descendant(of: result, matching: find.byType(Scrollable)),
        findsNothing,
      );
      for (final label in ['Cân nặng (kg)', 'Vòng eo (cm)', '+1,00', '-1,00']) {
        expect(find.text(label), findsOneWidget);
        final rect = tester.getRect(find.text(label));
        expect(rect.left, greaterThanOrEqualTo(area.left));
        expect(rect.right, lessThanOrEqualTo(area.right));
      }
      expect(tester.takeException(), isNull, reason: '$width / $scale');
    }
    expect(gateway.calls, 0);
  });

  for (final narrow in [false, true]) {
    testWidgets(
      'Calendar uses exact measurements, guards duplicate dates, grid selects the requested day (narrow $narrow)',
      (tester) async {
        if (narrow) {
          tester.view.physicalSize = const Size(320, 740);
          tester.view.devicePixelRatio = 1;
          tester.platformDispatcher.textScaleFactorTestValue = 2;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        }
        final gateway = _Gateway()..gate = Completer();
        final snapshot = _snapshot(4, metrics: true);
        final media = ProgressPrivateMediaController(gateway: gateway)
          ..bind(_scope, snapshot);
        final progress = ProgressController(
          gateway: fake.Gateway(
            (s, r) async => ProgressReadResult(scope: s, snapshot: snapshot),
          ),
          initialRange: _range,
          idFactory: () => throw StateError('no writes'),
        );
        addTearDown(media.dispose);
        addTearDown(progress.dispose);
        await progress.bind(_scope);
        await tester.pumpWidget(
          _app(ProgressMilestoneComparison(controller: progress, media: media)),
        );
        expect(find.text('Cách nhau 5 ngày'), findsOneWidget);
        expect(find.text('+1,00'), findsOneWidget);
        expect(gateway.calls, 0);
        await tester.ensureVisible(
          find.byKey(const Key('progress-local-compare-first-date')),
        );
        await tester.tap(
          find.byKey(const Key('progress-local-compare-first-date')),
        );
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<InkWell>(
                find.byKey(const ValueKey('progress-day:2026-12-06')),
              )
              .onTap,
          isNull,
        );
        final day31 = find.descendant(
          of: find.byKey(const ValueKey('progress-day:2026-12-31')),
          matching: find.text('31'),
        );
        final paragraph = tester.renderObject<RenderParagraph>(day31);
        expect(
          paragraph.getBoxesForSelection(
            const TextSelection(baseOffset: 0, extentOffset: 2),
          ),
          hasLength(1),
        );
        expect(tester.takeException(), isNull);
        await tester.tap(find.byKey(const Key('progress-use-photo-dates')));
        await tester.pump();
        await tester.pump();
        await tester.tap(
          find.byKey(const ValueKey('progress-grid-photo:mock-1')),
        );
        await tester.pump();
        expect(progress.state.comparison?.start.value, '2026-12-05');
        expect(progress.state.comparison?.weightDelta, isNull);
        expect(progress.state.photoPair.map((p) => p.id), ['mock-1', 'mock-0']);
        expect(find.text('Cách nhau 1 ngày'), findsOneWidget);
        media.setForeground(false);
        media.setForeground(true);
        gateway.gate!.complete();
        await tester.pumpAndSettle();
        expect(find.byType(ProgressPhotoThumbnail), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'Explicit gallery intent opens the bounded grid, reset after tab exit',
    (tester) async {
      final gateway = _Gateway()..gate = Completer();
      final snapshot = _snapshot(10);
      final media = ProgressPrivateMediaController(gateway: gateway)
        ..bind(_scope, snapshot);
      final progress = ProgressController(
        gateway: fake.Gateway(
          (s, r) async => ProgressReadResult(scope: s, snapshot: snapshot),
        ),
        initialRange: _range,
        idFactory: () => throw StateError('no writes'),
      );
      addTearDown(media.dispose);
      addTearDown(progress.dispose);
      await progress.bind(_scope);
      selectGalleryMilestones(progress, media, null);
      final view = _app(
        ProgressMilestoneComparison(controller: progress, media: media),
      );
      await tester.pumpWidget(view);
      await tester.pump();
      expect(find.byType(ProgressPhotoGrid), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(view);
      expect(find.byType(ProgressPhotoGrid), findsNothing);
      gateway.gate!.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'Viewer swipes between dates and requires confirmation before delete',
    (tester) async {
      final gateway = _Gateway();
      final media = ProgressPrivateMediaController(gateway: gateway)
        ..bind(_scope, _snapshot(2));
      addTearDown(media.dispose);
      String? deleted;
      await tester.pumpWidget(
        _app(
          ProgressPrivatePhotoPanel(
            controller: media,
            onCompare: (_) {},
            onDelete: (p) => deleted = p.id,
          ),
        ),
      );
      await tester.tap(
        find.byKey(ProgressPrivatePhotoPanel.openPhotoKey('mock-0')),
      );
      await tester.pumpAndSettle();
      expect(media.state.frames.single.photo.id, 'mock-0');
      await tester.drag(find.byType(InteractiveViewer), const Offset(-260, 0));
      await tester.pumpAndSettle();
      expect(media.state.frames.single.photo.id, 'mock-1');
      await tester.tap(find.byKey(const Key('progress-viewer-delete')));
      await tester.pumpAndSettle();
      expect(deleted, isNull);
      await tester.tap(find.text('Xác nhận xóa ảnh'));
      await tester.pumpAndSettle();
      expect(deleted, 'mock-1');
      expect(find.byType(InteractiveViewer), findsNothing);
    },
  );
}
