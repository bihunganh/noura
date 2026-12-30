import 'dart:async';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as paths;
import 'package:sqflite/sqflite.dart';

import '../core/theme/noura_theme.dart';
import '../features/food_logging/data/sqlite_diary_repository.dart';
import '../features/food_logging/domain/diary_storage_failure.dart';
import '../features/food_logging/presentation/food_diary_page.dart';
import 'local_catalog_pilot.dart';
import 'local_catalog_pilot_data.dart';

const androidDevelopmentOwner = 'offline-development-profile-v1';
const androidDevelopmentDatabase = 'noura_food_development.v1.db';

Future<SqliteDiaryRepository> openAndroidDevelopmentDiary() async =>
    SqliteDiaryRepository.open(
      factory: databaseFactory,
      path: paths.join(await getDatabasesPath(), androidDevelopmentDatabase),
      ownerId: androidDevelopmentOwner,
    );

/// One explicitly approved offline development profile. No persona switch,
/// real sign-in or Supabase bootstrap; no claim of multi-account authentication.
class AndroidFoodDevelopmentApp extends StatefulWidget {
  const AndroidFoodDevelopmentApp({
    super.key,
    this.openDiary,
    this.loadCatalogProjection,
  });
  final Future<SqliteDiaryRepository> Function()? openDiary;
  final String Function()? loadCatalogProjection;

  @override
  State<AndroidFoodDevelopmentApp> createState() =>
      _AndroidFoodDevelopmentAppState();
}

class _AndroidFoodDevelopmentAppState extends State<AndroidFoodDevelopmentApp> {
  LocalCatalogPilot? catalog;
  String? catalogError;
  Future<SqliteDiaryRepository>? pending;
  SqliteDiaryRepository? repository;

  @override
  void initState() {
    super.initState();
    _loadCatalog();
    _open();
  }

  void _loadCatalog() {
    catalog = null;
    catalogError = null;
    try {
      catalog = LocalCatalogPilot(
        projection:
            widget.loadCatalogProjection?.call() ?? localCatalogPilotData,
      );
    } catch (_) {
      catalogError =
          'Local catalog could not load. New logs are disabled. '
          'Saved diary snapshots remain available; storage has not been reset.';
    }
  }

  void _open() {
    pending = (widget.openDiary ?? openAndroidDevelopmentDiary)().then((
      value,
    ) async {
      if (!mounted) {
        await value.close();
      } else {
        repository = value;
      }
      return value;
    });
  }

  @override
  void dispose() {
    final opened = repository;
    if (opened != null) unawaited(opened.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'NOURA Android development',
    theme: NouraTheme.light,
    home: FutureBuilder<SqliteDiaryRepository>(
      future: pending,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(
              child: CircularProgressIndicator(key: Key('storage-opening')),
            ),
          );
        }
        if (snapshot.hasError) {
          final error = snapshot.error;
          return Scaffold(
            appBar: AppBar(title: const Text('Development diary storage')),
            body: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Text(
                    error is DiaryStorageFailure
                        ? error.message
                        : 'Cannot open local diary. Existing data has not been reset.',
                    key: const Key('storage-open-error'),
                  ),
                  FilledButton(
                    onPressed: () => setState(_open),
                    child: const Text('Retry opening'),
                  ),
                ],
              ),
            ),
          );
        }
        return FoodDiaryPage(
          repository: snapshot.requireData,
          catalog: catalog,
          catalogPresentation:
              catalog?.presentation ??
              const FoodCatalogPresentation(
                notice: 'Local catalog unavailable · saved snapshot history',
                initialGrams: '',
              ),
          catalogError: catalogError,
          onRetryCatalog: () => setState(_loadCatalog),
          storageNotice:
              'Android development · local SQLite · one fixed offline profile. '
              'No real account authentication or sync. Data survives app restart; '
              'uninstall / clear app data removes it. '
              'Local catalog pilot: 40 reviewed, unpublished items; no import or release.',
        );
      },
    ),
  );
}
