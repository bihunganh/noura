import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'dev/progress_native_diag.dart';

/// Headless diagnostic, no product UI/auth/config/provider composition.
/// Startup is idle. Only fixed native commands can explicitly open synthetic DB.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('noura.progress.native.diag');
  if (!Platform.isAndroid) return;
  final identity = await channel.invokeMethod<String>('identity');
  if (identity != 'com.example.noura.progressm3diag/$npRun') return;
  final controller = ProgressNativeDiag(
    emit: (event) async {
      final safe = Map<String, dynamic>.from(event);
      final canonical = safe.remove('canonical_synthetic_row');
      if (canonical != null) {
        safe['row_sha256'] = await channel.invokeMethod<String>(
          'digest',
          canonical,
        );
      }
      await channel.invokeMethod<void>('checkpoint', jsonEncode(safe));
    },
  );
  Future<void> perform(Object? action) async {
    try {
      if (action is! String || !npActions.contains(action)) return;
      await controller.command(action);
    } catch (_) {
      await channel.invokeMethod<void>(
        'checkpoint',
        jsonEncode({'checkpoint': 'STOPPED_REDACTED'}),
      );
    }
  }

  channel.setMethodCallHandler((call) async {
    if (call.method == 'command') {
      await perform(call.arguments);
    }
  });
  final initial = await channel.invokeMethod<String>('ready');
  // Do not await a deliberate hold barrier in main/native intent dispatch.
  if (initial != null) {
    perform(initial);
  }
}
