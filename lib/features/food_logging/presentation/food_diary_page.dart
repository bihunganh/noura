import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';

import '../application/food_diary_controller.dart';
import '../domain/food_diary.dart';

/// Display-only context for new selections; never used to refresh saved basis.
class FoodCatalogPresentation {
  const FoodCatalogPresentation({
    this.notice = 'DEVELOPMENT FIXTURE · unpublished historical starter subset',
    this.itemLabel = 'Development fixture',
    this.emptyMessage = 'No fixture match. Try another name or preparation.',
    this.initialGrams = '100',
    this.qualifier,
    this.describe,
  });

  final String notice;
  final String itemLabel;
  final String emptyMessage;
  final String initialGrams;
  final String Function(FoodBasis)? qualifier;
  final String Function(FoodBasis)? describe;
}

class FoodDiaryPage extends StatefulWidget {
  const FoodDiaryPage({
    super.key,
    required this.repository,
    required this.catalog,
    required this.storageNotice,
    this.catalogPresentation = const FoodCatalogPresentation(),
    this.catalogError,
    this.onRetryCatalog,
    this.clock,
  });

  final DiaryRepository repository;
  final CatalogReader? catalog;
  final String? catalogError;
  final VoidCallback? onRetryCatalog;
  final String storageNotice;
  final FoodCatalogPresentation catalogPresentation;
  final DateTime Function()? clock;

  @override
  State<FoodDiaryPage> createState() => _FoodDiaryPageState();
}

class _FoodDiaryPageState extends State<FoodDiaryPage> {
  late final FoodDiaryController controller;

  @override
  void initState() {
    super.initState();
    controller = FoodDiaryController(widget.repository, clock: widget.clock);
    unawaited(controller.load());
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) => Scaffold(
      appBar: AppBar(title: const Text('Food diary · development')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(widget.storageNotice, key: const Key('storage-notice')),
              if (widget.catalogError != null) ...[
                Text(
                  widget.catalogError!,
                  key: const Key('catalog-load-error'),
                ),
                TextButton(
                  key: const Key('retry-catalog'),
                  onPressed: widget.onRetryCatalog,
                  child: const Text('Retry catalog'),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      controller.date,
                      key: const Key('diary-date'),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: controller.saving ? null : _chooseDate,
                    icon: const Icon(Icons.calendar_today),
                    label: const Text('Date'),
                  ),
                ],
              ),
              NutritionSummary(
                nutrition: controller.totals,
                label: 'Daily totals',
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                key: const Key('add-food'),
                onPressed:
                    controller.saving ||
                        widget.catalog == null ||
                        controller.loading ||
                        controller.error != null
                    ? null
                    : () => _edit(),
                icon: const Icon(Icons.add),
                label: const Text('Add food'),
              ),
              if (controller.loading)
                const Padding(
                  padding: EdgeInsets.all(20),
                  child: Center(
                    child: CircularProgressIndicator(key: Key('diary-loading')),
                  ),
                ),
              if (controller.error != null) ...[
                Text(controller.error!, key: const Key('diary-error')),
                TextButton(
                  onPressed: controller.saving ? null : () => controller.load(),
                  child: const Text('Reload diary'),
                ),
              ],
              if (!controller.loading) ...[
                if (controller.entries.isEmpty && controller.error == null)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                      'No food logged for this date.',
                      key: Key('diary-empty'),
                    ),
                  ),
                for (final meal in foodMeals.where(
                  (meal) =>
                      foodMeals.indexOf(meal) < 4 ||
                      controller.entries.any((e) => e.meal == meal),
                )) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 20, bottom: 8),
                    child: Text(
                      meal,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  if (!controller.entries.any((e) => e.meal == meal))
                    const Text('No entries'),
                  for (final entry in controller.entries.where(
                    (e) => e.meal == meal,
                  ))
                    Card(
                      key: ValueKey('entry-${entry.id}'),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.food.name,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            Text(entry.food.preparation),
                            Text(
                              '${entry.grams.decimal} g · saved snapshot',
                              key: ValueKey('grams-${entry.id}'),
                            ),
                            NutritionSummary(nutrition: entry.nutrition),
                            Row(
                              children: [
                                TextButton(
                                  onPressed: controller.saving
                                      ? null
                                      : () => _edit(entry),
                                  child: const Text('Edit'),
                                ),
                                TextButton(
                                  onPressed: controller.saving
                                      ? null
                                      : () => _delete(entry),
                                  child: const Text('Delete'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ],
            ],
          ),
        ),
      ),
    ),
  );

  Future<void> _chooseDate() async {
    final now = controller.clock();
    final first = DateTime(1900);
    final last = DateTime(now.year, now.month, now.day);
    final selected = await showDatePicker(
      context: context,
      initialDate: _pickerInitialDate(controller.date, first, last),
      firstDate: first,
      lastDate: last,
    );
    if (selected != null && mounted) {
      await controller.load(selectedDate: diaryDate(selected));
    }
  }

  Future<void> _edit([DiaryEntry? entry]) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => FoodEntryPage(
          controller: controller,
          catalog: widget.catalog,
          catalogPresentation: widget.catalogPresentation,
          existing: entry,
        ),
      ),
    );
  }

  Future<void> _delete(DiaryEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this food log?'),
        content: Text(
          '${entry.food.name}\n${entry.grams.decimal} g · ${entry.meal}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirm-delete'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete log'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) await controller.remove(entry);
  }
}

class NutritionSummary extends StatelessWidget {
  const NutritionSummary({super.key, required this.nutrition, this.label});
  final FoodNutrition nutrition;
  final String? label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Text(
      '${label == null ? '' : '$label · '}'
      '${nutrition.values['kcal']!.display(0)} kcal · '
      'Protein ${nutrition.values['protein']!.display(1)} g · '
      'Carb ${nutrition.values['carb']!.display(1)} g · '
      'Fat ${nutrition.values['fat']!.display(1)} g',
    ),
  );
}

class FoodEntryPage extends StatefulWidget {
  const FoodEntryPage({
    super.key,
    required this.controller,
    required this.catalog,
    this.catalogPresentation = const FoodCatalogPresentation(),
    this.existing,
  });
  final FoodDiaryController controller;
  final CatalogReader? catalog;
  final FoodCatalogPresentation catalogPresentation;
  final DiaryEntry? existing;

  @override
  State<FoodEntryPage> createState() => _FoodEntryPageState();
}

class _FoodEntryPageState extends State<FoodEntryPage> {
  final query = TextEditingController();
  late final TextEditingController grams;
  FoodBasis? selected;
  List<FoodBasis> results = [];
  String meal = 'Meal 1';
  late String date;
  bool loading = false;
  String? searchError;
  String? inputError;
  int generation = 0;
  Timer? debounce;
  DiaryEntry? submitted;

  @override
  void initState() {
    super.initState();
    final entry = widget.existing;
    selected = entry?.food;
    meal = entry?.meal ?? 'Meal 1';
    date = entry?.date ?? widget.controller.date;
    grams = TextEditingController(
      text: entry?.grams.decimal ?? widget.catalogPresentation.initialGrams,
    );
    if (entry == null) unawaited(_search());
  }

  @override
  void dispose() {
    debounce?.cancel();
    generation++;
    query.dispose();
    grams.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final current = ++generation;
    setState(() {
      loading = true;
      searchError = null;
    });
    try {
      final found = await widget.catalog!.search(query.text);
      if (!mounted || current != generation) return;
      setState(() {
        results = found;
        loading = false;
      });
    } catch (_) {
      if (!mounted || current != generation) return;
      setState(() {
        loading = false;
        searchError = 'Could not search. Your query is kept.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.controller,
    builder: (context, _) {
      FoodNutrition? preview;
      String? gramError;
      String? dateError;
      try {
        validateDiaryDate(
          date,
          widget.controller.clock(),
          existingDate: widget.existing?.date,
        );
      } on FormatException catch (error) {
        dateError = widget.existing == null
            ? '$date cannot be used for a new log. Choose today or one of the '
                  'previous 365 dates before saving.'
            : error.message;
      }
      if (selected != null) {
        try {
          preview = selected!.per100g.forGrams(FoodAmount.grams(grams.text));
        } on FormatException catch (error) {
          gramError = error.message;
        }
      }
      return Scaffold(
        appBar: AppBar(
          title: Text(
            widget.existing == null ? 'Add food' : 'Edit saved snapshot',
          ),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text(widget.catalogPresentation.notice),
                const SizedBox(height: 16),
                if (dateError != null)
                  Text(dateError, key: const Key('diary-date-error')),
                if (selected == null) ...[
                  TextField(
                    key: const Key('food-search'),
                    controller: query,
                    maxLength: 120,
                    decoration: const InputDecoration(
                      labelText: 'Search name or preparation',
                    ),
                    onChanged: (_) {
                      generation++; // Immediately invalidate a stale in-flight query.
                      debounce?.cancel();
                      debounce = Timer(
                        const Duration(milliseconds: 250),
                        _search,
                      );
                    },
                  ),
                  if (loading)
                    const Center(
                      child: CircularProgressIndicator(
                        key: Key('search-loading'),
                      ),
                    ),
                  if (searchError != null) ...[
                    Text(searchError!),
                    TextButton(
                      onPressed: _search,
                      child: const Text('Retry search'),
                    ),
                  ],
                  if (!loading && searchError == null && results.isEmpty)
                    Text(
                      widget.catalogPresentation.emptyMessage,
                      key: const Key('search-empty'),
                    ),
                  if (!loading && searchError == null)
                    for (final food in results)
                      Card(
                        child: ListTile(
                          key: ValueKey('food-${food.key}'),
                          title: Text(food.name),
                          subtitle: Text(
                            '${food.preparation}\n${widget.catalogPresentation.itemLabel} · '
                            '${food.per100g.values['kcal']!.display(0)} kcal / 100 g',
                          ),
                          isThreeLine: true,
                          onTap: () => setState(() {
                            selected = food;
                          }),
                        ),
                      ),
                ] else ...[
                  Text(
                    selected!.name,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  Text(selected!.preparation),
                  if (widget.existing == null &&
                      widget.catalogPresentation.qualifier != null)
                    Text(
                      widget.catalogPresentation.qualifier!(selected!),
                      key: const Key('catalog-qualifier'),
                    ),
                  Text(
                    'Source: ${(jsonDecode(selected!.provenanceJson) as Map)['reference']} · '
                    '${selected!.catalogVersion} / item ${selected!.itemVersion}',
                  ),
                  if (widget.existing == null &&
                      widget.catalogPresentation.describe != null)
                    ExpansionTile(
                      key: const Key('catalog-source-details'),
                      title: const Text('Source qualifier and provenance'),
                      children: [
                        SelectableText(
                          widget.catalogPresentation.describe!(selected!),
                        ),
                      ],
                    ),
                  if (widget.existing != null)
                    const Text(
                      'Gram edits use this saved basis and version, even if the catalog changes.',
                    ),
                  NutritionSummary(
                    nutrition: selected!.per100g,
                    label: 'Per 100 g',
                  ),
                  TextField(
                    key: const Key('food-grams'),
                    controller: grams,
                    enabled: !widget.controller.saving,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Grams',
                      suffixText: 'g',
                      errorText: gramError,
                      helperText: '> 0 to 5000 g · at most 4 decimal places',
                    ),
                    onChanged: (_) => setState(() {
                      inputError = null;
                      submitted = null;
                    }),
                  ),
                  if (preview != null)
                    NutritionSummary(
                      key: const Key('nutrition-preview'),
                      nutrition: preview,
                      label: 'Preview',
                    ),
                  DropdownButtonFormField<String>(
                    key: const Key('food-meal'),
                    initialValue: meal,
                    decoration: const InputDecoration(labelText: 'Meal'),
                    items: [
                      for (final value in foodMeals)
                        DropdownMenuItem(value: value, child: Text(value)),
                    ],
                    onChanged: widget.controller.saving
                        ? null
                        : (value) => setState(() {
                            meal = value!;
                            submitted = null;
                          }),
                  ),
                  TextButton(
                    onPressed: widget.controller.saving ? null : _chooseDate,
                    child: Text('Diary date: $date'),
                  ),
                  if (inputError != null)
                    Text(inputError!, key: const Key('input-error')),
                  if (widget.controller.error != null)
                    Text(
                      widget.controller.error!,
                      key: const Key('save-error'),
                    ),
                  FilledButton(
                    key: const Key('save-food'),
                    onPressed:
                        widget.controller.saving ||
                            preview == null ||
                            dateError != null
                        ? null
                        : _save,
                    child: Text(
                      widget.controller.saving ? 'Saving…' : 'Save log',
                    ),
                  ),
                  if (widget.existing == null)
                    TextButton(
                      onPressed: widget.controller.saving
                          ? null
                          : () => setState(() {
                              selected = null;
                              submitted = null;
                            }),
                      child: const Text('Choose another food'),
                    ),
                ],
              ],
            ),
          ),
        ),
      );
    },
  );

  Future<void> _chooseDate() async {
    final today = widget.controller.clock();
    final existing = widget.existing;
    final minimum = DateTime(today.year, today.month, today.day - 365);
    final oldDate = existing == null ? null : DateTime.parse(existing.date);
    final first = oldDate != null && oldDate.isBefore(minimum)
        ? oldDate
        : minimum;
    final last = DateTime(today.year, today.month, today.day);
    bool selectableDay(DateTime day) {
      try {
        validateDiaryDate(diaryDate(day), today, existingDate: existing?.date);
        return true;
      } on FormatException {
        return false;
      }
    }

    final initial = _pickerInitialDate(date, first, last);
    final picked = await showDatePicker(
      context: context,
      initialDate: selectableDay(initial) ? initial : minimum,
      firstDate: first,
      lastDate: last,
      selectableDayPredicate: selectableDay,
    );
    if (picked != null && mounted) {
      setState(() {
        date = diaryDate(picked);
        inputError = null;
        submitted = null;
      });
    }
  }

  Future<void> _save() async {
    try {
      final old = widget.existing;
      validateDiaryDate(
        date,
        widget.controller.clock(),
        existingDate: old?.date,
      );
      submitted ??= old == null
          ? DiaryEntry(
              id: _entryId(),
              ownerId: widget.controller.repository.ownerId,
              food: selected!,
              grams: FoodAmount.grams(grams.text),
              date: date,
              meal: meal,
              createdAt: widget.controller.clock().toUtc(),
              updatedAt: widget.controller.clock().toUtc(),
              version: 1,
            )
          : old.edit(
              grams: grams.text,
              meal: meal,
              date: date,
              now: widget.controller.clock().toUtc(),
            );
      final saved = await widget.controller.save(
        submitted!,
        expectedVersion: old?.version,
      );
      if (saved && mounted) Navigator.pop(context);
    } on FormatException catch (error) {
      if (mounted) setState(() => inputError = error.message);
    }
  }
}

// Only the picker's highlighted candidate is bounded. The form's date changes
// exclusively after explicit picker confirmation; cancel preserves its context.
DateTime _pickerInitialDate(String date, DateTime first, DateTime last) {
  final current = DateTime.parse(date);
  if (current.isBefore(first)) return first;
  if (current.isAfter(last)) return last;
  return current;
}

String _entryId() => List.generate(
  16,
  (_) => Random.secure().nextInt(256),
).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
