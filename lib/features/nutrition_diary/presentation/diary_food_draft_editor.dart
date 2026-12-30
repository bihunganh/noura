import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/vi_format.dart';
import '../../assistant/domain/assistant_action.dart';
import '../../assistant/presentation/natural_input.dart';
import '../../assistant/data/voice_transcription.dart';
import '../../food_logging/domain/food_diary.dart';
import '../application/diary_food_sentence.dart';
import '../domain/meal_names.dart';
import '../application/portion_reference.dart';
import 'portion_picker.dart';
import 'food_mass_picker.dart';
import 'meal_picker.dart' show mealIcon;

/// Owned by one add form, never persisted or shared between account sessions.
final class DiaryFoodDraftMemory {
  _Draft? _draft;
  bool get hasPending => _draft != null;
  void clear() => _draft = null;
}

typedef _Context = ({String text, String day, String today, int meal});

final class _Draft {
  _Draft(this.source, this.parsed, {required bool speech})
    : meal = parsed.meal,
      rows = [
        for (final (index, item) in parsed.items.indexed)
          _Dish(index, item, speech && parsed.items.length == 1),
      ];
  final _Context source;
  final DiaryFoodSentence parsed;
  final List<_Dish> rows;
  int meal;
  int first = 0;

  List<FoodInput>? resolve(DateTime today) {
    if (source.today != diaryDate(today) ||
        rows.any((row) => row.item == null || row.weight == null)) {
      return null;
    }
    try {
      return [
        for (final row in rows)
          parsed.resolve(
            row.id,
            today: today,
            chosenMeal: meal,
            edited: row.item,
            grams: row.grams,
          ),
      ];
    } on FormatException {
      return null;
    }
  }
}

final class _Dish {
  factory _Dish(int id, DiaryFoodItem food, bool speech) => _Dish._(
    id,
    food,
    speech ? food.speechSuggestion : null,
    speech && food.grams != null && food.portion == null,
  );

  _Dish._(
    this.id,
    DiaryFoodItem food,
    DiaryFoodItem? suggestion,
    this.keepSpokenMass,
  ) : item = suggestion ?? food,
      suggested = suggestion != null,
      description = [
        if (food.portion != null) food.portion,
        (suggestion ?? food).label,
      ].join(' '),
      grams = food.grams == null ? '' : _formatGrams(food.grams!);

  final int id;
  DiaryFoodItem? item;
  bool suggested;
  bool keepSpokenMass;
  String description;
  String grams;
  String? problem;
  PortionEstimate? estimate;
  PortionEstimate? get suggestion =>
      grams.isEmpty ? PortionEstimate.suggest(item) : null;
  PhoServing? get pho =>
      grams.isEmpty &&
          item != null &&
          (item!.portion == null ||
              const {'1 tô', '1 bát'}.contains(item!.portion))
      ? PhoSample.forDish(item!.query)
      : null;

  FoodAmount? get weight {
    try {
      return FoodAmount.grams(grams.trim().replaceAll(',', '.'));
    } on FormatException {
      return null;
    }
  }

  void rename(String text) {
    suggested = false;
    description = text;
    estimate = null;
    // Keep explicit spoken grams across name corrections, even while
    // the field is temporarily empty. Counts and estimates invalidate them.
    if (!keepSpokenMass) grams = '';
    try {
      item = DiaryFoodItem.description(text);
      if (item!.portion != null) {
        keepSpokenMass = false;
        grams = '';
      }
      problem = null;
    } on FormatException catch (error) {
      item = null;
      problem = error.message;
    }
  }
}

/// Local parsing only. The ordinary diary still owns search, preview and save.
class DiaryFoodDraftEditor extends StatefulWidget {
  const DiaryFoodDraftEditor({
    super.key,
    required this.text,
    required this.today,
    required this.date,
    required this.meal,
    required this.replacing,
    required this.onUse,
    required this.onCancel,
    this.memory,
    this.onPause,
    this.onEstimates,
    this.onQuick,
    this.onPho,
  });

  final TextEditingController text;
  final DateTime Function() today;
  final String date;
  final int meal;
  final bool replacing;
  final ValueChanged<List<FoodInput>> onUse;
  final ValueChanged<List<FoodInput>>? onQuick;
  final VoidCallback onCancel;
  final DiaryFoodDraftMemory? memory;
  final void Function(PhoServing, String, int)? onPho;
  final VoidCallback? onPause;
  final ValueChanged<Map<FoodInput, PortionEstimate>>? onEstimates;

  @override
  State<DiaryFoodDraftEditor> createState() => _DiaryFoodDraftEditorState();
}

String diaryDraftGrams(FoodInput draft) => _formatGrams(draft.grams);

String _formatGrams(FoodAmount grams) => grams.decimal
    .replaceFirst(RegExp(r'0+$'), '')
    .replaceFirst(RegExp(r'\.$'), '')
    .replaceAll('.', ',');

class _DiaryFoodDraftEditorState extends State<DiaryFoodDraftEditor> {
  final _local = DiaryFoodDraftMemory();
  DiaryFoodDraftMemory get _memory => widget.memory ?? _local;
  _Context get _source => (
    text: widget.text.text.trim(),
    day: widget.date,
    meal: widget.meal,
    today: diaryDate(widget.today()),
  );
  String? error;
  int? editing;

  @override
  void initState() {
    super.initState();
    _checkContext();
  }

  @override
  void didUpdateWidget(DiaryFoodDraftEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    _checkContext();
  }

  void _checkContext() {
    final draft = _memory._draft;
    if (draft != null && draft.source != _source) {
      _reset();
      error = 'Ngày, bữa hoặc nội dung đã đổi. Hãy xem lại bản nháp.';
    }
  }

  void _reset() {
    _memory.clear();
    error = null;
    editing = null;
  }

  void _analyze(String raw, {bool speech = false}) {
    if (!mounted || raw != widget.text.text.trim()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _reset();
      final timer = Stopwatch()..start();
      try {
        final parsed = DiaryFoodSentence.parse(
          raw,
          today: widget.today(),
          defaultDay: widget.date,
          defaultMeal: widget.meal,
        );
        draftTiming(DraftStage.food, timer, DraftResult.ok);
        _memory._draft = _Draft(_source, parsed, speech: speech);
      } on FormatException catch (e) {
        draftTiming(DraftStage.food, timer, DraftResult.rejected);
        error = e.message;
      }
    });
    final draft = _memory._draft;
    if (draft == null || widget.onQuick == null || widget.replacing) return;
    // Never discard an incomplete row or infer the cooking method of a
    // generic egg. All entries must have a supported unit or explicit mass.
    for (final row in draft.rows) {
      if (row.suggested || (row.weight == null && row.suggestion == null)) {
        return;
      }
      if (PortionReference.forDraft(row.item!.query, row.suggestion) == null) {
        return;
      }
    }
    for (final row in draft.rows) {
      final portion = row.suggestion;
      if (portion != null) {
        row.estimate = portion;
        row.grams = portion.grams.replaceAll('.', ',');
      }
    }
    _use(draft, quick: true);
  }

  void _use(_Draft draft, {bool quick = false}) {
    if (!mounted || !identical(draft, _memory._draft)) return;
    if (draft.source != _source) {
      setState(_checkContext);
      return;
    }
    final latest = draft.resolve(widget.today());
    if (latest == null) return;
    final index = draft.rows.indexWhere((row) => row.id == draft.first);
    widget.onEstimates?.call({
      for (final (i, row) in draft.rows.indexed) latest[i]: ?row.estimate,
    });
    final first = latest.removeAt(index);
    (quick ? widget.onQuick! : widget.onUse)([first, ...latest]);
  }

  void _remove(_Draft draft, _Dish dish) {
    FocusScope.of(context).unfocus();
    setState(() {
      draft.rows.remove(dish);
      if (draft.rows.isEmpty) {
        widget.text.clear();
        _reset();
        return;
      }
      if (draft.first == dish.id) draft.first = draft.rows.first.id;
      if (editing == dish.id) editing = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final draft = _memory._draft;
    final theme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: AppColors.of(context).lilac,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Padding(
                padding: const EdgeInsets.all(11),
                child: Icon(
                  Icons.auto_awesome_rounded,
                  size: 22,
                  color: AppColors.of(context).onAccent,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text('Bạn vừa ăn gì?', style: theme.headlineSmall)),
          ],
        ),
        const SizedBox(height: 14),
        NaturalInput(
          controller: widget.text,
          workout: false,
          previewSpeech: true,
          enabled: true,
          showAction: draft == null,
          onChanged: () => setState(_reset),
          onInterpret: _analyze,
          onSpeechPreview: (raw) => _analyze(raw, speech: true),
        ),
        const SizedBox(height: 12),
        if (error != null)
          Semantics(
            liveRegion: true,
            child: Text(
              error!,
              style: theme.bodyMedium?.copyWith(
                color: AppColors.of(context).error,
              ),
            ),
          )
        else if (draft == null)
          Material(
            color: AppColors.of(context).surfacePrimary,
            borderRadius: BorderRadius.circular(18),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        mealIcon(widget.meal),
                        size: 20,
                        color: AppColors.of(context).primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Mặc định · ${mealName(widget.meal)} · ${viDay(widget.date)}',
                          style: theme.labelLarge,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          )
        else
          _review(draft),
        if (draft != null ||
            widget.text.text.trim().isNotEmpty ||
            error != null)
          TextButton(
            key: const Key('nutrition-draft-cancel'),
            onPressed: () {
              _reset();
              widget.onCancel();
            },
            child: const Text('Hủy bản nháp'),
          ),
      ],
    );
  }

  String? _estimateSummary(_Draft draft) {
    final accepted = draft.rows
        .map((row) => row.estimate)
        .whereType<PortionEstimate>()
        .toList();
    if (accepted.isEmpty) return null;
    final total = accepted
        .map(
          (part) =>
              part.ref.previewPer100g.forGrams(FoodAmount.grams(part.grams)),
        )
        .reduce((a, b) => a + b);
    String amount(String key) => viNumber(total.values[key]!.display(1));
    return 'Ước tính ${accepted.length}/${draft.rows.length} món đã chọn khẩu phần · ${amount('kcal')} kcal · Đạm ${amount('protein')} g · Tinh bột và đường ${amount('carb')} g · Béo ${amount('fat')} g';
  }

  Widget _review(_Draft draft) {
    final foods = draft.resolve(widget.today());
    final theme = Theme.of(context).textTheme;
    final day = draft.parsed.day;
    final date = day == draft.source.today ? 'Hôm nay' : viDay(day);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: AppColors.of(context).surfacePrimary,
          borderRadius: BorderRadius.circular(20),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              PopupMenuButton<int>(
                key: const Key('nutrition-draft-meal'),
                tooltip: 'Đổi bữa ăn',
                initialValue: draft.meal,
                onSelected: (value) => setState(() => draft.meal = value),
                itemBuilder: (context) => [
                  for (final slot in visibleMealSlots)
                    PopupMenuItem(
                      key: Key('nutrition-draft-meal-$slot'),
                      value: slot,
                      child: Row(
                        children: [
                          Icon(mealIcon(slot)),
                          const SizedBox(width: 10),
                          Flexible(child: Text(mealName(slot))),
                        ],
                      ),
                    ),
                ],
                child: Ink(
                  color: AppColors.of(context).primary,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        mealIcon(draft.meal),
                        color: AppColors.of(context).onPrimary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '${mealName(draft.meal)} · $date',
                          style: theme.titleMedium?.copyWith(
                            color: AppColors.of(context).onPrimary,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.expand_more_rounded,
                        color: AppColors.of(context).onPrimary,
                      ),
                    ],
                  ),
                ),
              ),
              for (final dish in draft.rows) ...[
                if (dish != draft.rows.first) const Divider(height: 1),
                _row(draft, dish, foods != null && draft.rows.length > 1),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (_estimateSummary(draft) case final summary?)
          Text(summary, key: const Key('nutrition-draft-estimate-total')),
        if (foods == null) ...[
          Text(
            draft.rows.any((r) => r.pho != null)
                ? (draft.rows.length > 1
                      ? 'Bỏ dòng phở khỏi nháp để tiếp tục ghi các món khác.'
                      : 'Bản nháp chưa tính vào tổng ngày.')
                : draft.rows.any((r) => r.suggestion != null)
                ? 'Dùng phần ước tính hoặc chạm vào món để điền số gam. Bạn sẽ kiểm tra lại trước khi lưu.'
                : 'Chưa có quy đổi cho phần ăn này. Chạm vào món để bổ sung khối lượng nếu biết. Bản nháp chưa tính vào tổng ngày.',
          ),
          if (widget.onPause != null && widget.memory != null) ...[
            const SizedBox(height: 8),
            OutlinedButton(
              key: const Key('nutrition-draft-pause'),
              onPressed: widget.onPause,
              child: const Text('Bổ sung sau'),
            ),
            Text(
              'Bản nháp chỉ được giữ khi màn Thêm món ăn còn mở.',
              style: theme.bodySmall,
            ),
          ],
        ] else ...[
          Semantics(
            liveRegion: true,
            child: Text(
              foods.length == 1
                  ? '${diaryDraftGrams(foods.single)} g · ${mealName(draft.meal)} · ${viDay(day)}'
                  : 'Tổng khối lượng ${_formatGrams(foods.map((food) => food.grams).reduce((a, b) => a + b))} g',
              key: const Key('nutrition-draft-preview'),
              style: theme.titleMedium,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            foods.length == 1
                ? 'Chọn đúng món và cách chế biến để xem dinh dưỡng trước khi lưu.'
                : 'Chạm vào món muốn tìm trước. Bạn sẽ kiểm tra dinh dưỡng và xác nhận lưu từng món.',
          ),
          if (widget.replacing)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Dùng bản nháp này sẽ thay nội dung đang nhập.'),
            ),
          const SizedBox(height: 12),
          FilledButton(
            key: const Key('nutrition-draft-use'),
            onPressed: () => _use(draft),
            child: const Text('Chọn món'),
          ),
        ],
      ],
    );
  }

  Widget _row(_Draft draft, _Dish dish, bool picking) {
    final i = dish.id;
    final open = editing == i;
    final weight = dish.weight;
    final item = dish.item;
    final label = item?.label ?? 'Kiểm tra tên món';
    final picked = picking && draft.first == i;
    final theme = Theme.of(context).textTheme;
    void toggle() {
      FocusScope.of(context).unfocus();
      setState(() => editing = open ? null : i);
    }

    final amounts = [
      if (item?.portion != null) item!.portion!,
      if (weight != null)
        '${dish.estimate == null ? '' : '≈ '}${_formatGrams(weight)} g',
      if (weight == null && item?.portion == null && dish.pho == null)
        'Cần bổ sung thông tin',
    ];
    return Column(
      key: Key('nutrition-draft-item-$i'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (dish.suggested)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
            child: Text(
              'Tên món gợi ý · Chạm tên để sửa',
              style: theme.bodySmall,
            ),
          ),
        Row(
          children: [
            Expanded(
              child: Semantics(
                selected: picking ? picked : null,
                button: true,
                child: InkWell(
                  key: Key('nutrition-draft-choice-$i'),
                  onTap: picking
                      ? () => setState(() => draft.first = i)
                      : toggle,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 2, 10),
                    child: Row(
                      children: [
                        if (picking) ...[
                          Icon(
                            picked
                                ? Icons.radio_button_checked
                                : Icons.radio_button_off,
                            size: 20,
                            color: picked
                                ? AppColors.of(context).secondary
                                : AppColors.of(context).textSecondary,
                          ),
                          const SizedBox(width: 8),
                        ],
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${label[0].toUpperCase()}${label.substring(1)}',
                                style: theme.titleMedium,
                              ),
                              Text(
                                amounts.join(' · '),
                                style: theme.bodyMedium?.copyWith(
                                  color: weight == null
                                      ? AppColors.of(context).warning
                                      : AppColors.of(context).secondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            IconButton(
              key: Key('nutrition-draft-edit-$i'),
              tooltip: open ? 'Thu gọn $label' : 'Sửa $label',
              icon: Icon(
                open ? Icons.expand_less : Icons.edit_outlined,
                size: 20,
              ),
              onPressed: toggle,
            ),
            IconButton(
              key: Key('nutrition-draft-remove-$i'),
              tooltip: 'Bỏ $label khỏi bản nháp',
              icon: const Icon(Icons.close_rounded, size: 20),
              onPressed: () => _remove(draft, dish),
            ),
          ],
        ),
        if (dish.pho case final sample?)
          PhoSampleCard(
            sample,
            key: ValueKey(dish.description),
            onCreate:
                draft.rows.length == 1 &&
                    widget.onPho != null &&
                    draft.source.today == diaryDate(widget.today())
                ? (v) => widget.onPho!(v, draft.parsed.day, draft.meal)
                : null,
          )
        else if (dish.suggestion case final suggested?)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: FilledButton.tonal(
              key: Key('portion-use-$i'),
              onPressed: () {
                FocusScope.of(context).unfocus();
                setState(() {
                  dish.estimate = suggested;
                  dish.keepSpokenMass = false;
                  dish.grams = suggested.grams.replaceAll('.', ',');
                  editing = null;
                });
                if (draft.rows.length == 1 &&
                    widget.onQuick != null &&
                    !widget.replacing) {
                  _use(draft, quick: true);
                }
              },
              child: Text(
                'Dùng ước tính · ${suggested.ref.title}\n${suggested.summary}',
                textAlign: TextAlign.center,
              ),
            ),
          )
        else if (dish.estimate case final estimate?)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
            child: Text(
              '${estimate.ref.title} · ${estimate.ref.basis}',
              style: theme.bodySmall,
            ),
          ),
        if (open)
          Padding(
            // Keep the input focused when a keystroke removes the estimate above.
            key: Key('nutrition-draft-fields-$i'),
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
            child: Column(
              children: [
                TextFormField(
                  key: Key('nutrition-draft-name-$i'),
                  initialValue: dish.description,
                  maxLength: 150,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: 'Món và khẩu phần',
                    counterText: '',
                    errorText: dish.problem,
                    errorMaxLines: 3,
                  ),
                  onChanged: (value) => setState(() => dish.rename(value)),
                ),
                const SizedBox(height: 12),
                const Text('Tổng khối lượng ăn được'),
                _DraftMassPicker(
                  key: ValueKey(dish.description),
                  fieldKey: Key('nutrition-draft-grams-$i'),
                  initialValue: dish.grams,
                  onChanged: (value) => setState(() {
                    dish.estimate = null;
                    dish.grams = value;
                  }),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Preserve keyboard focus while the rest of the dish summary updates.
/// The parent replaces this widget when a renamed dish invalidates its mass.
class _DraftMassPicker extends StatefulWidget {
  const _DraftMassPicker({
    required super.key,
    required this.fieldKey,
    required this.initialValue,
    required this.onChanged,
  });

  final Key fieldKey;
  final String initialValue;
  final ValueChanged<String> onChanged;

  @override
  State<_DraftMassPicker> createState() => _DraftMassPickerState();
}

class _DraftMassPickerState extends State<_DraftMassPicker> {
  late final _grams = TextEditingController(text: widget.initialValue);

  @override
  void dispose() {
    _grams.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FoodMassPicker(
    fieldKey: widget.fieldKey,
    controller: _grams,
    onChanged: () => widget.onChanged(_grams.text),
  );
}
