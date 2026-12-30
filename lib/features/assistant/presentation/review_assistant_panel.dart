import 'package:flutter/material.dart';
import 'voice_food_input.dart';
import '../../progress_review/presentation/review_display.dart';
import 'food_action_panel.dart';
import '../domain/assistant_scope.dart';
import '../application/intent_router.dart';
import '../application/module_request.dart';
import '../application/review_workout_week.dart';
import '../application/review_assistant.dart';
import '../domain/assistant_intent.dart';

class ReviewAssistantPanel extends StatefulWidget {
  const ReviewAssistantPanel({
    super.key,
    required this.scope,
    this.suggestions,
    this.openModule,
    this.workoutToday,
    this.suggestWeight = false,
    this.suggestWorkout = false,
    this.foodTextPilot = false,
    this.foodSpeech = const bool.fromEnvironment('NOURA_M5_VOSK_FOOD'),
    this.showFood = const bool.fromEnvironment('NOURA_M5_VOICE_DEV'),
  });
  final SuggestionFactory? suggestions;
  final OpenModule? openModule;
  final WorkoutToday? workoutToday;
  final bool suggestWeight;
  final bool suggestWorkout;
  final bool showFood;
  final bool foodTextPilot;
  final bool foodSpeech;
  bool get foodAvailable => foodTextPilot || showFood;
  final AssistantScope scope;
  @override
  State<ReviewAssistantPanel> createState() => _ReviewAssistantPanelState();
}

class _ReviewAssistantPanelState extends State<ReviewAssistantPanel> {
  final input = TextEditingController();
  final turns = <({String question, String answer})>[];
  bool open = false, busy = false, useAi = false;
  int epoch = 0;
  FoodPrefill? prefill;
  @override
  void dispose() {
    input.dispose();
    turns.clear();
    super.dispose();
  }

  @override
  void didUpdateWidget(ReviewAssistantPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.showFood != widget.showFood ||
        oldWidget.foodSpeech != widget.foodSpeech ||
        (oldWidget.openModule == null) != (widget.openModule == null) ||
        oldWidget.suggestWeight != widget.suggestWeight ||
        oldWidget.suggestWorkout != widget.suggestWorkout ||
        oldWidget.foodTextPilot != widget.foodTextPilot ||
        !identical(oldWidget.workoutToday, widget.workoutToday) ||
        !identical(oldWidget.suggestions, widget.suggestions) ||
        !oldWidget.scope.current ||
        !identical(oldWidget.scope.lease.request, widget.scope.lease.request)) {
      epoch++;
      busy = false;
      turns.clear();
      useAi = false;
      prefill = null;
      input.clear();
      open = false;
    }
  }

  Future<void> ask(String query) async {
    final s = widget.scope;
    if (busy || !open || !s.current || query.trim().isEmpty) return;
    final openAction = widget.openModule;
    final request = openAction == null
        ? null
        : ModuleRequest.fromChat(s, query);
    if (openAction != null && request != null) {
      final turn = ++epoch;
      setState(() {
        busy = true;
        input.clear();
      });
      String? notice;
      try {
        if (await openAction(request)) {
          notice = 'Đã lưu. Hãy kiểm tra Tổng kết sau khi tải lại.';
        }
      } catch (_) {
        notice =
            'Chưa xác minh được kết quả. Kiểm tra trong màn hình của mục này trước khi thao tác lại.';
      } finally {
        request.clear();
        if (mounted && turn == epoch && open) {
          setState(() {
            busy = false;
            if (notice != null && s.current) {
              if (turns.length >= 10) turns.removeAt(0);
              turns.add((question: 'Thao tác từ Trợ lý', answer: notice));
            }
          });
        }
      }
      return;
    }
    if (widget.foodAvailable &&
        ReviewAssistant(s).classify(query) == AssistantIntent.food) {
      setState(() {
        prefill = FoodPrefill(query.trim());
        input.clear();
      });
      return;
    }
    final submitted = input.value;
    final generation = ++epoch;
    setState(() => busy = true);
    String answer;
    try {
      answer = await IntentRouter(
        s,
        useAi ? widget.suggestions?.call(s) : null,
        workoutToday: widget.workoutToday,
      ).answer(query);
    } catch (_) {
      answer = 'Không thể đọc dữ liệu. Hãy tải lại Tổng kết.';
    }
    if (!mounted || generation != epoch || !open || !s.current) return;
    setState(() {
      busy = false;
      if (turns.length >= 10) turns.removeAt(0);
      turns.add((question: query.trim(), answer: answer));
      // A quick question chip must not erase a different, unfinished question.
      if (input.value == submitted && submitted.text == query) input.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.scope.current) return const SizedBox.shrink();
    if (!open) {
      return FilledButton.tonalIcon(
        onPressed: () => setState(() => open = true),
        icon: const Icon(Icons.auto_awesome_outlined),
        label: const Text('Hỏi về giai đoạn này'),
      );
    }
    final theme = Theme.of(context);
    final range = widget.scope.selection.range;
    final examples = [
      if (widget.suggestWorkout) '“Thêm hiệp chính 60 kg x 8 lần”',
      if (widget.suggestWeight)
        '“Ghi cân nặng 70 kg ngày ${reviewDate(range.end.value)}”',
    ];
    return Card(
      color: theme.colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.auto_awesome_outlined,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Trợ lý NOURA',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: 'Đóng và xóa cuộc trò chuyện',
                  onPressed: () => setState(() {
                    epoch++;
                    busy = false;
                    input.clear();
                    turns.clear();
                    prefill = null;
                    useAi = false;
                    open = false;
                  }),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            Text(
              reviewPeriod(range.start.value, range.end.value),
              style: theme.textTheme.labelLarge,
            ),
            Text(
              useAi
                  ? 'Gemini đang hỗ trợ nhận diện câu hỏi'
                  : widget.foodTextPilot
                  ? 'Bạn có thể ghi món sau khi xác nhận.'
                  : examples.isEmpty
                  ? 'Chỉ xem dữ liệu trong khoảng này.'
                  : 'Chỉ lưu khi bạn xác nhận.',
              style: theme.textTheme.bodyMedium,
            ),
            if (busy) const LinearProgressIndicator(),
            if (widget.foodAvailable)
              ExpansionTile(
                key: ObjectKey(prefill),
                initiallyExpanded: prefill != null,
                onExpansionChanged: (expanded) {
                  if (!expanded && prefill != null) {
                    setState(() => prefill = null);
                  }
                },
                title: Text(
                  widget.foodTextPilot
                      ? 'Thêm một món vào nhật ký'
                      : 'Ghi nhanh một món',
                ),
                children: [
                  FoodReceiptCheck(scope: widget.scope),
                  VoiceFoodInput(
                    scope: widget.scope,
                    prefill: prefill,
                    allowSpeech: !widget.foodTextPilot || widget.foodSpeech,
                    limitedPreview: widget.foodTextPilot,
                  ),
                ],
              ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final q in [
                  'Tóm tắt tiến trình',
                  'Dinh dưỡng',
                  'Buổi tập',
                  'Kỷ lục',
                  'Số đo',
                  'Mốc ảnh',
                ])
                  ActionChip(
                    label: Text(q),
                    onPressed: busy ? null : () => ask(q),
                  ),
              ],
            ),
            for (final t in turns.reversed.take(2)) ...[
              const Divider(),
              Text(t.question, style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              Text(
                _displayAnswer(t.answer),
                style: theme.textTheme.bodyMedium?.copyWith(height: 1.5),
              ),
            ],
            if (turns.length > 2)
              ExpansionTile(
                title: const Text('Các câu hỏi trước'),
                children: [
                  for (final t in turns.reversed.skip(2))
                    ListTile(
                      title: Text(t.question),
                      subtitle: Text(_displayAnswer(t.answer)),
                    ),
                ],
              ),
            const SizedBox(height: 12),
            TextField(
              controller: input,
              enabled: !busy,
              maxLength: 500,
              minLines: 1,
              maxLines: 4,
              textInputAction: TextInputAction.send,
              onSubmitted: ask,
              hintLocales: const [Locale('vi', 'VN')],
              enableIMEPersonalizedLearning: false,
              autocorrect: false,
              decoration: InputDecoration(
                hintText: 'Hỏi về khoảng đã chọn',
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  tooltip: 'Gửi câu hỏi',
                  onPressed: busy ? null : () => ask(input.text),
                  icon: const Icon(Icons.send_rounded),
                ),
              ),
            ),
            if (widget.openModule != null && examples.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text('Ví dụ ${examples.join(' hoặc ')}.'),
              ),
            if (widget.suggestions != null)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(
                  useAi ? 'Gemini đang bật' : 'Gemini (tùy chọn)',
                  style: theme.textTheme.labelLarge,
                ),
                leading: const Icon(Icons.tune_rounded),
                children: [
                  const Text(
                    'Chỉ gửi loại câu hỏi và mã chủ đề qua máy chủ. Gemini không nhận câu bạn nhập, số liệu, ảnh hay âm thanh.',
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'AI dùng chung 5 lượt/phút, 30 lượt/ngày. Hết lượt, NOURA trả lời trên máy. Đóng trò chuyện sẽ tắt Gemini.',
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Dùng Gemini trong cuộc trò chuyện này'),
                    value: useAi,
                    onChanged: busy
                        ? null
                        : (value) => setState(() => useAi = value),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

// The router's stable source text is also used by benchmark receipts.
// Localize generated values for display, never the user's question or names.
String _displayAnswer(String answer) => answer
    .split('\n')
    .map((line) {
      if (line.startsWith('PR ')) {
        final end = RegExp(
          r' · \d{4}-\d\d-\d\d · (?:\d+\.\d+ kg × )?\d+ lần$',
        ).firstMatch(line);
        return end == null
            ? line
            : 'Kỷ lục ${line.substring(3, end.start)}${reviewDetails(end[0]!)}';
      }
      if (line.contains('Các bài có dữ liệu gồm')) return line;
      return reviewDetails(line)
          .replaceAll('lịch tập M2', 'lịch tập')
          .replaceAll(
            'Đang dùng dữ liệu cục bộ.',
            'NOURA đang trả lời trên máy.',
          )
          .replaceAll('Volume ', 'Tổng khối lượng tập · ')
          .replaceAll('kg·rep', 'kg·lần')
          .replaceAll('protein ', 'chất đạm ')
          .replaceAll('carb ', 'chất bột đường ')
          .replaceAll('Chưa có PR', 'Chưa ghi nhận kỷ lục');
    })
    .join('\n');
