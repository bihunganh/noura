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
        title: 'NOURA',
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: NouraEmptyState(
            icon: Icons.settings_suggest_rounded,
            title: 'Chưa thể mở ứng dụng',
            message: startupError == null
                ? 'Bản cài đặt chưa có đủ cấu hình kết nối. Hãy liên hệ người cung cấp ứng dụng.'
                : 'Hãy kiểm tra kết nối và mở lại NOURA. Nếu vẫn không được, hãy liên hệ người cung cấp ứng dụng.',
            tone: NouraFeedbackTone.information,
          ),
        ),
      ),
    );
  }
}
