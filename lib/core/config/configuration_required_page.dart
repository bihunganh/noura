import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';
import '../widgets/noura_page.dart';
import 'supabase_config.dart';

class ConfigurationRequiredPage extends StatelessWidget {
  const ConfigurationRequiredPage({
    required this.config,
    this.startupError,
    super.key,
  });

  final SupabaseConfig config;
  final String? startupError;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(),
      home: NouraPage(
        title: 'Development setup',
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.settings_suggest_rounded, size: 48),
                const SizedBox(height: AppSpacing.md),
                Text(
                  'Supabase configuration required',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  '${startupError ?? config.validationError}\n\nRun with the local config file described in README.md.',
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
