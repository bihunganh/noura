import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/config/configuration_required_page.dart';
import 'package:noura/core/config/supabase_config.dart';

void main() {
  String legacyJwt(String role) {
    final payload = base64Url
        .encode(utf8.encode(jsonEncode(<String, Object>{'role': role})))
        .replaceAll('=', '');
    return 'header.$payload.signature';
  }

  test('valid configuration is accepted', () {
    const config = SupabaseConfig(
      url: 'https://project.supabase.co',
      publishableKey: 'sb_publishable_example',
    );
    expect(config.isValid, isTrue);
  });

  test('configuration trims accepted URL and publishable key', () {
    const config = SupabaseConfig(
      url: '  https://project.supabase.co  ',
      publishableKey: '  sb_publishable_synthetic-test  ',
    );
    expect(config.isValid, isTrue);
    expect(config.normalizedUrl, 'https://project.supabase.co');
    expect(config.normalizedPublishableKey, 'sb_publishable_synthetic-test');
  });

  test('modern secret key is rejected', () {
    const config = SupabaseConfig(
      url: 'https://project.supabase.co',
      publishableKey: 'sb_secret_synthetic-test-only',
    );
    expect(config.isValid, isFalse);
  });

  test('legacy anon JWT is accepted', () {
    final config = SupabaseConfig(
      url: 'https://project.supabase.co',
      publishableKey: legacyJwt('anon'),
    );
    expect(config.isValid, isTrue);
  });

  test('legacy service-role JWT is rejected', () {
    final config = SupabaseConfig(
      url: 'https://project.supabase.co',
      publishableKey: legacyJwt('service_role'),
    );
    expect(config.isValid, isFalse);
  });

  test('malformed and whitespace keys are rejected', () {
    for (final key in <String>[' ', 'header.not-base64.signature', 'key']) {
      final config = SupabaseConfig(
        url: 'https://project.supabase.co',
        publishableKey: key,
      );
      expect(config.isValid, isFalse, reason: 'key must be rejected');
    }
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
