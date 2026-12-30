import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// Already locked and registered by the app. Do not change the dependency graph.
// ignore: depend_on_referenced_packages
import 'package:shared_preferences/shared_preferences.dart';

final appearanceProvider = NotifierProvider<Appearance, ThemeMode>(
  Appearance.new,
);

/// Device preference only. No account identifiers or diary data are stored.
class Appearance extends Notifier<ThemeMode> {
  static const _key = 'noura.appearance.v1';
  bool _chosen = false;
  Future<void> _pending = Future.value();

  @override
  ThemeMode build() {
    unawaited(_restore());
    return ThemeMode.system;
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_key);
      if (!ref.mounted || _chosen) return;
      state =
          ThemeMode.values.where((e) => e.name == saved).firstOrNull ??
          ThemeMode.system;
    } catch (_) {
      // Unsupported test hosts and unavailable stores keep the platform theme.
    }
  }

  Future<bool> select(ThemeMode mode) {
    _chosen = true;
    state = mode;
    final task = _pending.then((_) async {
      try {
        return await (await SharedPreferences.getInstance()).setString(
          _key,
          mode.name,
        );
      } catch (_) {
        return false;
      }
    });
    _pending = task.then<void>((_) {});
    return task;
  }
}

extension ThemeChoice on ThemeMode {
  String get label => switch (this) {
    ThemeMode.system => 'Theo máy',
    ThemeMode.light => 'Sáng',
    ThemeMode.dark => 'Tối',
  };
  IconData get icon => switch (this) {
    ThemeMode.system => Icons.brightness_auto_outlined,
    ThemeMode.light => Icons.light_mode_outlined,
    ThemeMode.dark => Icons.dark_mode_outlined,
  };
}

Future<void> chooseAppearance(BuildContext context, WidgetRef ref) async {
  final selected = ref.read(appearanceProvider);
  final mode = await showModalBottomSheet<ThemeMode>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
        ? AnimationStyle.noAnimation
        : null,
    builder: (sheet) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                'Giao diện',
                style: Theme.of(sheet).textTheme.titleLarge,
              ),
            ),
            for (final option in ThemeMode.values)
              ListTile(
                key: ValueKey('appearance-${option.name}'),
                leading: Icon(option.icon),
                title: Text(option.label),
                selected: option == selected,
                trailing: option == selected
                    ? const Icon(Icons.check_rounded)
                    : null,
                onTap: () => Navigator.pop(sheet, option),
              ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    ),
  );
  if (!context.mounted || mode == null) return;
  final saved = await ref.read(appearanceProvider.notifier).select(mode);
  if (!saved && context.mounted && ref.read(appearanceProvider) == mode) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Chỉ áp dụng được trong lần mở này.')),
    );
  }
}
