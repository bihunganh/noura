import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';
import '../theme/noura_theme.dart';
import '../widgets/noura_empty_state.dart';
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
      theme: NouraTheme.light,
      home: NouraPage(
        title: 'Development setup',
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: NouraEmptyState(
            icon: Icons.settings_suggest_rounded,
            title: 'Supabase configuration required',
            message:
                '${startupError ?? config.validationError}\n\nRun with the local config file described in README.md.',
            tone: NouraFeedbackTone.information,
          ),
        ),
      ),
    );
  }
}
