import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _capture = bool.fromEnvironment('NOURA_CAPTURE');
bool _loaded = false;

/// Only synthetic widget fixtures. System fonts stay on the test host.
Future<void> loadM6Fonts() async {
  if (!_capture || _loaded) return;
  await TestWidgetsFlutterBinding.instance.runAsync(() async {
    final fonts = [
      for (final name in ['segoeui', 'seguisb', 'segoeuib'])
        File(
          'C:/Windows/Fonts/$name.ttf',
        ).readAsBytesSync().buffer.asByteData(),
    ];
    for (final alias in ['Roboto', 'Ahem', 'Segoe UI']) {
      final loader = FontLoader(alias);
      for (final data in fonts) {
        loader.addFont(Future.value(data));
      }
      await loader.load();
    }
    final icons = File(
      'C:/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    );
    if (icons.existsSync()) {
      await (FontLoader(
            'MaterialIcons',
          )..addFont(Future.value(icons.readAsBytesSync().buffer.asByteData())))
          .load();
    }
    _loaded = true;
  });
}

Future<void> captureM6(WidgetTester tester, String name) async {
  if (!_capture) return;
  if (const bool.fromEnvironment('NOURA_LARGE_QA') &&
      const {
        'today',
        'diary',
        'nutrition-start',
        'nutrition-add-manual',
        'nutrition-portion-review',
        'workout-new',
        'workout-history',
        'progress',
        'review',
        'onboarding-goal',
        'onboarding-plan-beginner',
        'onboarding-activity',
      }.contains(name)) {
    final previous = tester.view.physicalSize;
    tester.view.physicalSize = const Size(320, 740);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    try {
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'Narrow viewport $name');
      await _save(tester, 'large-$name');
    } finally {
      tester.view.physicalSize = previous;
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      await tester.pumpAndSettle();
    }
  }
  await _save(tester, name);
}

Future<void> _save(WidgetTester tester, String name) async {
  final view = tester.binding.renderViews.single;
  final layer = view.debugLayer! as OffsetLayer;
  final area =
      Offset.zero & (tester.view.physicalSize / tester.view.devicePixelRatio);
  await tester.runAsync(() async {
    final image = await layer.toImage(area, pixelRatio: 2);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final out = Directory('build/m6-8022-shots')..createSync(recursive: true);
      File(
        '${out.path}/$name.png',
      ).writeAsBytesSync(data!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}
