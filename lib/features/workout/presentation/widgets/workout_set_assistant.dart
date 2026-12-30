import 'package:flutter/material.dart';

import '../../../assistant/application/module_text.dart';
import '../../../assistant/domain/assistant_action.dart';
import '../../../assistant/application/vietnamese_draft.dart';
import '../../domain/workout.dart';

/// Local text entry for a single exercise. The session editor remains the sole
/// owner of the draft, server preview, explicit confirmation and pending queue.
class WorkoutSetAssistant extends StatefulWidget {
  const WorkoutSetAssistant({
    super.key,
    required this.mode,
    required this.onDraft,
  });

  final WorkoutLoadMode mode;
  final bool Function(WorkingSetInput input) onDraft;

  @override
  State<WorkoutSetAssistant> createState() => _WorkoutSetAssistantState();
}

class _WorkoutSetAssistantState extends State<WorkoutSetAssistant> {
  bool open = false;
  String value = '';
  String? error;

  bool get repsOnly => widget.mode == WorkoutLoadMode.repsOnly;
  String get example => repsOnly ? '12 lần' : '60,5 kg x 8 lần';

  void _close() {
    setState(() {
      open = false;
      value = '';
      error = null;
    });
  }

  void _add() {
    if (!mounted || !open) return;
    final text = normalizeVietnameseDraft(
      value,
    ).replaceAll(RegExp(r'(?:ki|ky)\b'), 'kg');
    final sentence = RegExp(r'^[0-9]').hasMatch(text)
        ? 'Thêm hiệp chính $text'
        : text;
    late final WorkingSetInput input;
    try {
      input = parseSetSentence(sentence, widget.mode);
    } on FormatException {
      setState(() {
        error = repsOnly
            ? 'Bài này chỉ đếm số lần. Hãy nhập như “$example”.'
            : 'Nhập mức tạ mỗi lần và số lần, ví dụ “$example”.';
      });
      return;
    }
    if (!widget.onDraft(input)) {
      setState(
        () => error = 'Chưa thêm được hiệp. Hãy kiểm tra lại bài tập đang mở.',
      );
      return;
    }
    _close();
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(
        content: Text(
          'Đã thêm hiệp vào bản nháp. Hãy kiểm tra trước khi lưu buổi tập.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!open) {
      return FilledButton.tonalIcon(
        onPressed: () => setState(() => open = true),
        icon: const Icon(Icons.auto_awesome_outlined),
        label: const Text('Trợ lý ghi hiệp'),
      );
    }
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Trợ lý ghi hiệp', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        TextField(
          autofocus: true,
          autocorrect: false,
          hintLocales: const [Locale('vi', 'VN')],
          enableIMEPersonalizedLearning: false,
          maxLength: 160,
          minLines: 1,
          maxLines: 3,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            labelText: repsOnly ? 'Số lần' : 'Mức tạ và số lần',
            hintText: example,
            errorText: error,
            errorMaxLines: 4,
          ),
          onChanged: (text) {
            value = text;
            if (error != null) setState(() => error = null);
          },
        ),
        Text(
          'Ví dụ “$example”. Hiệp chính sẽ được đánh dấu đã tập. Bạn có thể sửa trước khi lưu buổi tập.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        FilledButton(onPressed: _add, child: const Text('Thêm vào bản nháp')),
        TextButton(onPressed: _close, child: const Text('Hủy nhập')),
      ],
    );
  }
}
