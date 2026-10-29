import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'core/theme/noura_theme.dart';
import 'development/development_catalog_reader.dart';
import 'development/android_food_development_app.dart';
import 'development/food_fixture.dart';
import 'features/food_logging/data/memory_diary_repository.dart';
import 'features/food_logging/presentation/food_diary_page.dart';

void main() {
  // Fail closed even if this development entrypoint is selected for release.
  if (!kDebugMode) {
    throw StateError('Food fixtures are debug-development only.');
  }
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android
        ? const AndroidFoodDevelopmentApp()
        : const FoodDevelopmentApp(),
  );
}

class FoodDevelopmentApp extends StatefulWidget {
  const FoodDevelopmentApp({super.key});

  @override
  State<FoodDevelopmentApp> createState() => _FoodDevelopmentAppState();
}

class _FoodDevelopmentAppState extends State<FoodDevelopmentApp> {
  final catalog = DevelopmentCatalogReader(developmentFoods());
  final repositories = {
    for (final owner in ['dev-alice', 'dev-bob'])
      owner: MemoryDiaryRepository(owner),
  };
  String owner = 'dev-alice';

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'NOURA food development',
    theme: NouraTheme.light,
    home: Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  const Text('Offline development profile: '),
                  DropdownButton<String>(
                    key: const Key('development-owner'),
                    value: owner,
                    items: [
                      for (final value in repositories.keys)
                        DropdownMenuItem(value: value, child: Text(value)),
                    ],
                    onChanged: (value) => setState(() => owner = value!),
                  ),
                ],
              ),
            ),
            Expanded(
              child: FoodDiaryPage(
                key: ValueKey(owner),
                repository: repositories[owner]!,
                catalog: catalog,
                storageNotice:
                    'Prototype A · session memory only. '
                    'Closing or reloading loses logs. Offline test profiles, not real authentication.',
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
