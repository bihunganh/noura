import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/vi_format.dart';
import '../../auth/application/auth_controller.dart';
import '../../auth/domain/auth_models.dart';
import '../../food_logging/domain/food_diary.dart';
import '../../onboarding/domain/fiber_target.dart';
import '../../progress_review/application/review_providers.dart';
import '../../progress_review/domain/nutrition_adherence.dart';
import '../application/daily_goal_provider.dart';
import '../application/nutrition_diary_controller.dart';

final _saveProvider = Provider<DailyGoalWriter?>((ref) {
  final write = ref.watch(dailyGoalWriterProvider);
  if (write == null) return null;
  return (owner, date, calories, expectedRecordedAt) async {
    final session = ref.read(authControllerProvider).session;
    void refresh() {
      if (ref.mounted &&
          identical(ref.read(authControllerProvider).session, session)) {
        ref.invalidate(diaryGoalProvider);
        ref.invalidate(reviewAppHostProvider);
      }
    }

    // A timeout does not cancel an in-flight RPC. Reconcile both when we
    // stop waiting and when the actual request eventually settles.
    try {
      await write(
        owner,
        date,
        calories,
        expectedRecordedAt,
      ).whenComplete(refresh).timeout(const Duration(seconds: 12));
    } on TimeoutException {
      refresh();
      rethrow;
    }
  };
});

Future<void> showCalorieEditor(
  BuildContext context,
  WidgetRef ref,
  DailyGoal goal,
  String date,
) {
  final session = ref.read(authControllerProvider).session;
  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _Editor(goal: goal, date: date, session: session),
  );
}

class _Editor extends ConsumerStatefulWidget {
  const _Editor({
    required this.goal,
    required this.date,
    required this.session,
  });
  final DailyGoal goal;
  final String date;
  final AuthSessionState session;

  @override
  ConsumerState<_Editor> createState() => _EditorState();
}

class _EditorState extends ConsumerState<_Editor> {
  late final input = TextEditingController(
    text: widget.goal.calories.toString(),
  );
  CalorieOptions get options => widget.goal.options!;
  bool deficit = false, saving = false, failed = false, conflict = false;
  int? get calories => options.fromInput(input.text, deficit: deficit);

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  void setAmount(int kcal, bool asDeficit) {
    setState(() {
      failed = false;
      deficit = asDeficit;
      input.text =
          (asDeficit
                  ? (options.maintenance - kcal).clamp(
                      0,
                      options.maintenance - options.min,
                    )
                  : kcal)
              .toString();
      input.selection = TextSelection(
        baseOffset: 0,
        extentOffset: input.text.length,
      );
    });
  }

  bool get current {
    final view = ref.read(nutritionDiaryControllerProvider);
    final latest = ref.read(diaryGoalProvider);
    return identical(
          ref.read(authControllerProvider).session,
          widget.session,
        ) &&
        widget.session.onboardingComplete &&
        widget.session.userId != null &&
        view.phase == NutritionDiaryPhase.ready &&
        view.date == widget.date &&
        diaryDate(ref.read(nutritionDiaryCalendarProvider)()) == widget.date &&
        !latest.isLoading &&
        latest.asData?.value?.recorded == widget.goal.recorded;
  }

  Future<void> save() async {
    final kcal = calories;
    final write = ref.read(_saveProvider);
    if (saving || kcal == null || write == null || !current) return;

    setState(() {
      saving = true;
      failed = false;
    });
    try {
      await write(
        widget.session.userId!,
        widget.date,
        kcal,
        widget.goal.recorded,
      );
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context);
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          failed = true;
          conflict = error is GoalRevisionConflict;
          saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider.select((s) => s.session));
    final view = ref.watch(nutritionDiaryControllerProvider);
    final latest = ref.watch(diaryGoalProvider);
    final revision = latest.asData?.value?.recorded;
    final t = Theme.of(context);
    if (!identical(auth, widget.session) ||
        view.date != widget.date ||
        view.phase != NutritionDiaryPhase.ready ||
        conflict ||
        (!saving && !latest.isLoading && !current)) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (identical(auth, widget.session) && view.date == widget.date)
                Text(
                  conflict ||
                          (revision != null && revision != widget.goal.recorded)
                      ? 'Mục tiêu đã thay đổi. Hãy đóng và kiểm tra mức mới trước khi chỉnh lại.'
                      : 'Chưa thể chỉnh mục tiêu. Hãy đóng và tải lại ngày đang xem.',
                ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Đóng'),
              ),
            ],
          ),
        ),
      );
    }
    final kcal = calories;
    final range = deficit
        ? '0 – ${viInteger(options.maintenance - options.min)}'
        : '${viInteger(options.min)} – ${viInteger(options.max)}';
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Mục tiêu calo', style: t.textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(
              'Duy trì · ${viInteger(options.maintenance)} kcal',
              style: t.textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            if (options.maintenance > options.min)
              Wrap(
                spacing: 10,
                children: [
                  for (final mode in [false, true])
                    ChoiceChip(
                      label: Text(mode ? 'Thâm hụt' : 'Mức nạp'),
                      selected: deficit == mode,
                      onSelected: saving
                          ? null
                          : (_) =>
                                setAmount(kcal ?? widget.goal.calories, mode),
                    ),
                ],
              ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('calorie-input'),
              enabled: !saving,
              controller: input,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(5),
              ],
              decoration: InputDecoration(
                labelText: deficit ? 'Thâm hụt' : 'Mức nạp',
                suffixText: 'kcal',
                helperText: kcal != null ? '$range kcal' : null,
                errorText: kcal == null ? '$range kcal' : null,
              ),
              onChanged: (_) => setState(() {
                failed = false;
              }),
            ),
            const SizedBox(height: 12),
            if (kcal != null)
              Semantics(
                liveRegion: true,
                child: Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    Text(
                      '${viInteger(kcal)} kcal',
                      style: t.textTheme.titleMedium?.copyWith(
                        color: t.colorScheme.primary,
                      ),
                    ),
                    Text(
                      'Chất xơ ${fiberTargetGrams(kcal)} g',
                      style: t.textTheme.titleMedium,
                    ),
                  ],
                ),
              ),
            TextButton(
              key: const Key('suggested-calories'),
              onPressed: saving
                  ? null
                  : () => setAmount(options.suggested, false),
              child: Text(
                'NOURA đề xuất · ${viInteger(options.suggested)} kcal',
                textAlign: TextAlign.center,
              ),
            ),
            if (failed)
              Text(
                'Chưa xác nhận được lần lưu này. Hãy kiểm tra mục tiêu trước khi thử lại.',
                style: TextStyle(color: t.colorScheme.error),
              ),
            FilledButton(
              key: const Key('save-calories'),
              onPressed: saving || !current || kcal == null ? null : save,
              child: Text(saving ? 'Đang lưu…' : 'Lưu mục tiêu'),
            ),
          ],
        ),
      ),
    );
  }
}
