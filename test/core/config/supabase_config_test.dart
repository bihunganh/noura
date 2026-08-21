import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/config/configuration_required_page.dart';
import 'package:noura/core/config/supabase_config.dart';

void main() {
  test('valid configuration is accepted', () {
    const config = SupabaseConfig(
      url: 'https://project.supabase.co',
      publishableKey: 'sb_publishable_example',
    );
    expect(config.isValid, isTrue);
  });

  test('missing URL is rejected safely', () {
    const config = SupabaseConfig(url: '', publishableKey: 'key');
    expect(config.validationError, 'SUPABASE_URL is missing.');
  });

  test('missing publishable key is rejected safely', () {
    const config = SupabaseConfig(
      url: 'https://project.supabase.co',
      publishableKey: '',
    );
    expect(config.validationError, 'SUPABASE_PUBLISHABLE_KEY is missing.');
  });

  testWidgets('configuration-required UI renders without throwing', (
    tester,
  ) async {
    const config = SupabaseConfig(url: '', publishableKey: '');
    await tester.pumpWidget(const ConfigurationRequiredPage(config: config));
    expect(find.text('Supabase configuration required'), findsOneWidget);
    expect(find.byType(Scaffold), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
