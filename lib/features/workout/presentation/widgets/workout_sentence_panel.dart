import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'workout_exercise_title.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/noura_buttons.dart';
import '../../../../core/widgets/noura_inline_message.dart';
import '../../../../core/widgets/noura_surface.dart';
import '../../../assistant/presentation/natural_input.dart';
import '../../../assistant/data/voice_transcription.dart';
import '../../application/workout_catalog_option.dart';
import '../../application/workout_sentence.dart';
import '../../domain/workout.dart';
import 'workout_numbers.dart';

class WorkoutSentencePanel extends StatefulWidget {
  const WorkoutSentencePanel({
    required this.catalog,
    required this.dateLabel,
    required this.isToday,
    this.refreshToday,
    this.isYesterday,
    this.refreshYesterday,
    required this.onStage,
    super.key,
  });
  final List<WorkoutCatalogOption> catalog;
  final String dateLabel;
  final bool Function() isToday;
  final Future<bool> Function()? refreshToday;
  final bool Function()? isYesterday;
  final Future<bool> Function()? refreshYesterday;
  // Never discard a relative day before validating the selected session date.
  static final _yesterday = RegExp(
    r'^\s*h[ôo]m\s+qua\b[\s,]*',
    caseSensitive: false,
  );
  final bool Function(List<WorkoutSentenceGroup>) onStage;
  static const previewKey = Key('workout-draft-preview');
  static const applyKey = Key('workout-draft-apply');
  static const errorKey = Key('workout-draft-question');

  @override
  State<WorkoutSentencePanel> createState() => _WorkoutSentencePanelState();
}

class _WorkoutSentencePanelState extends State<WorkoutSentencePanel> {
  final _controller = TextEditingController();
  List<WorkoutSentenceGroup>? _groups;
  String? _source;
  String? _question;
  WorkoutNameQuestion? _ambiguity;
  final _selections = <int, WorkoutCatalogOption>{};
  int _epoch = 0;
  bool _checking = false;

  void _invalidate() {
    _epoch++;
    _checking = false;
    _groups = null;
    _source = null;
    _question = null;
    _ambiguity = null;
    _selections.clear();
  }

  @override
  void didUpdateWidget(covariant WorkoutSentencePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(oldWidget.catalog, widget.catalog) ||
        oldWidget.dateLabel != widget.dateLabel) {
      _invalidate();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _reset() {
    if (!mounted) return;
    setState(_invalidate);
  }

  Future<bool> _checkDay(String text) async {
    final yesterday = WorkoutSentencePanel._yesterday.hasMatch(text);
    if (yesterday && mentionsWorkoutToday(text)) {
      setState(() {
        _invalidate();
        _question = 'Hãy nhập riêng từng ngày tập.';
      });
      return false;
    }
    if (!yesterday && !mentionsWorkoutToday(text)) return true;
    bool matches() =>
        yesterday ? widget.isYesterday?.call() == true : widget.isToday();
    if (matches()) return true;
    final epoch = _epoch;
    final original = _controller.text;
    setState(() => _checking = true);
    final current =
        await (yesterday ? widget.refreshYesterday : widget.refreshToday)
            ?.call();
    if (!mounted || epoch != _epoch) return false;
    setState(() => _checking = false);
    if (_controller.text != original) return false;
    if (current == true && matches()) return true;
    setState(() {
      _invalidate();
      _question = yesterday
          ? 'Bạn nói “hôm qua”. Hãy chọn đúng ngày tập hôm qua rồi xem lại bản nháp.'
          : 'Bạn nói “hôm nay” nhưng chưa xác nhận được ngày ${widget.dateLabel} là hôm nay. Hãy kiểm tra ngày tập hoặc bỏ “hôm nay” để dùng ngày đã chọn.';
    });
    return false;
  }

  Future<void> _read(String text) async {
    final epoch = _epoch;
    if (!mounted ||
        _checking ||
        _groups != null ||
        !await _checkDay(text) ||
        !mounted ||
        epoch != _epoch ||
        _groups != null ||
        text != _controller.text.trim()) {
      return;
    }
    final timer = Stopwatch()..start();
    try {
      final parsed = parseWorkoutSentence(
        text.replaceFirst(WorkoutSentencePanel._yesterday, ''),
        widget.catalog,
        selections: _selections,
      );
      draftTiming(DraftStage.workout, timer, DraftResult.ok);
      setState(() {
        _ambiguity = null;
        _groups = parsed;
        _source = _controller.text;
        _question = null;
      });
    } on WorkoutNameQuestion catch (error) {
      draftTiming(DraftStage.workout, timer, DraftResult.ambiguous);
      setState(() {
        _ambiguity = error;
        _source = _controller.text;
        _question = 'Bạn muốn chọn bài nào?';
      });
    } on FormatException catch (error) {
      draftTiming(DraftStage.workout, timer, DraftResult.rejected);
      setState(() {
        _ambiguity = null;
        _question = error.message;
      });
    }
  }

  Future<void> _stage(List<WorkoutSentenceGroup> groups) async {
    if (!mounted ||
        _checking ||
        !identical(_groups, groups) ||
        _controller.text != _source) {
      return;
    }
    if (!await _checkDay(_controller.text) ||
        !mounted ||
        !identical(_groups, groups) ||
        _controller.text != _source) {
      return;
    }
    _reset();
    if (!widget.onStage(groups) && mounted) {
      setState(
        () => _question =
            'Buổi tập hoặc danh mục đã thay đổi. Hãy kiểm tra lại trước khi thêm.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final groups = _groups;
    final ambiguity = _ambiguity;
    final inferred = groups != null && groups.any((g) => g.inferredCount);
    final theme = Theme.of(context).textTheme;
    return NouraSurface(
      color: AppColors.of(context).surfacePrimary,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.auto_awesome_rounded,
                color: AppColors.of(context).fitnessSuccess,
                size: 22,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text('Ghi nhanh cả buổi', style: theme.titleLarge),
              ),
            ],
          ),
          const SizedBox(height: 12),
          NaturalInput(
            controller: _controller,
            workout: true,
            workoutNames: widget.catalog
                .where((o) => !o.retired)
                .map((o) => o.displayName),
            enabled: !_checking,
            showAction: groups == null,
            onChanged: _reset,
            onInterpret: _read,
          ),
          if (_checking)
            const LinearProgressIndicator(
              semanticsLabel: 'Đang kiểm tra ngày tập',
            ),
          if (_question != null) ...[
            const SizedBox(height: 10),
            Semantics(
              liveRegion: true,
              child: NouraInlineMessage(
                key: WorkoutSentencePanel.errorKey,
                message: _question!,
                tone: NouraMessageTone.warning,
              ),
            ),
            if (ambiguity != null)
              for (final option in ambiguity.choices.take(10))
                TextButton(
                  key: ValueKey((
                    'workout-clarify',
                    option.exerciseId,
                    option.basisId,
                  )),
                  onPressed: _checking
                      ? null
                      : () {
                          if (!mounted ||
                              !identical(ambiguity, _ambiguity) ||
                              _controller.text != _source) {
                            return;
                          }
                          _selections[ambiguity.clause] = option;
                          _ambiguity = null;
                          _read(_controller.text.trim());
                        },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      WorkoutExerciseTitle(
                        option.exerciseId,
                        option.displayName,
                        style: theme.titleSmall,
                      ),
                      Text(option.basisLabel, style: theme.bodySmall),
                    ],
                  ),
                ),
          ],
          if (groups != null) ...[
            const SizedBox(height: 12),
            Semantics(
              key: WorkoutSentencePanel.previewKey,
              liveRegion: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Ngày tập • ${widget.dateLabel}',
                    style: theme.labelLarge,
                  ),
                  const SizedBox(height: 8),
                  if (inferred) ...[
                    Text(
                      groups.length == 1
                          ? 'Bạn muốn ghi 1 hiệp ${groups.single.option.displayName.toLowerCase()} gồm ${groups.single.reps} lần đúng không?'
                          : 'Có bài bạn chưa nói số hiệp. Ghi 1 hiệp cho mỗi mục còn thiếu nhé?',
                      style: theme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                  ],
                  for (final group in groups) ...[
                    _GroupRow(group),
                    const SizedBox(height: 8),
                  ],
                  Text(
                    'Các hiệp chính sẽ được đánh dấu đã tập. Bạn có thể sửa từng hiệp trước khi lưu.',
                    style: theme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            NouraPrimaryButton(
              key: WorkoutSentencePanel.applyKey,
              label: inferred ? 'Đúng rồi' : 'Đưa vào buổi tập',
              onPressed: () => _stage(groups),
            ),
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: _reset,
              child: const Text('Chỉnh sửa'),
            ),
          ],
          if (groups != null || _question != null)
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () {
                _controller.clear();
                _reset();
              },
              child: const Text('Hủy bản nháp'),
            ),
        ],
      ),
    );
  }
}

class _GroupRow extends StatelessWidget {
  const _GroupRow(this.group);
  final WorkoutSentenceGroup group;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final load = group.load;
    final weight = load == null
        ? ''
        : ' · ${workoutDisplayDecimal(load.decimal)} kg';
    final label = switch (group.side) {
      WorkoutSide.left => 'Trái',
      WorkoutSide.right => 'Phải',
      WorkoutSide.bilateral => 'Hai bên',
    };
    return Container(
      decoration: BoxDecoration(
        color: AppColors.of(context).surfaceSelected,
        borderRadius: BorderRadius.circular(14),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WorkoutExerciseTitle(
            group.option.exerciseId,
            group.option.displayName,
            style: theme.titleMedium,
          ),
          Text('${group.option.basisLabel} · $label', style: theme.bodySmall),
          const SizedBox(height: 6),
          Text(
            '${group.count} ${group.count == 1 ? 'set' : 'sets'} × ${group.reps} ${group.reps == 1 ? 'rep' : 'reps'}$weight',
            style: theme.labelLarge?.copyWith(
              color: AppColors.of(context).fitnessSuccess,
              fontWeight: FontWeight.w800,
            ),
          ),
          Text(
            '${group.count} hiệp × ${group.reps} lần$weight',
            style: theme.bodySmall,
          ),
        ],
      ),
    );
  }
}
