import 'package:flutter/material.dart';
import '../../workout/application/workout_session_draft.dart';
import '../../workout/domain/workout.dart';
import '../domain/assistant_action.dart';
import '../application/module_text.dart';

/// Only stages a local draft. The module owns the server preview, acknowledgement,
/// receipt, and restart handling. No asynchronous write callback on this widget.
class ModuleTextPanel extends StatefulWidget {
  const ModuleTextPanel.weight({
    super.key,
    required bool Function(WeightInput) onDraft,
  }) : entries = null,
       stageWeight = onDraft,
       stageSet = null;
  const ModuleTextPanel.set({
    super.key,
    required List<WorkoutExerciseDraft> this.entries,
    required bool Function(WorkoutExerciseDraft, WorkingSetInput) onDraft,
  }) : stageSet = onDraft,
       stageWeight = null;
  final List<WorkoutExerciseDraft>? entries;
  final bool Function(WeightInput)? stageWeight;
  final bool Function(WorkoutExerciseDraft, WorkingSetInput)? stageSet;
  @override
  State<ModuleTextPanel> createState() => _ModuleTextPanelState();
}

class _ModuleTextPanelState extends State<ModuleTextPanel> {
  final field = TextEditingController();
  WorkoutExerciseDraft? selected;
  String? error;
  @override
  void dispose() {
    field.dispose();
    super.dispose();
  }

  void stage() {
    var ok = false;
    try {
      final entry = selected;
      if (widget.stageWeight case final apply?) {
        ok = apply(parseWeightSentence(field.text));
      } else if (entry != null && widget.entries!.contains(entry)) {
        ok = widget.stageSet!(entry, parseSetSentence(field.text, entry.mode));
      }
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    if (ok) field.clear();
    setState(
      () => error = ok
          ? null
          : 'Hãy kiểm tra câu nhập, đơn vị và dữ liệu đang mở. Chưa lưu.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final entries = widget.entries;
    final example = entries == null
        ? 'Ghi cân nặng 70,5 kg ngày 12/12/2026'
        : selected?.mode == WorkoutLoadMode.repsOnly
        ? 'Thêm hiệp chính 12 lần'
        : 'Thêm hiệp chính 60 kg x 8 lần';
    return ExpansionTile(
      title: Text(
        entries == null
            ? 'Trợ lý · Ghi cân nặng'
            : 'Trợ lý · Thêm một hiệp chính',
      ),
      children: [
        if (entries != null)
          for (final e in entries.indexed)
            ListTile(
              title: Text('${e.$1 + 1}. ${e.$2.displayName}'),
              subtitle: Text(switch (e.$2.side) {
                WorkoutSide.left => 'Bên trái',
                WorkoutSide.right => 'Bên phải',
                _ => 'Hai bên',
              }),
              selected: identical(e.$2, selected),
              trailing: identical(e.$2, selected)
                  ? const Icon(Icons.check)
                  : null,
              onTap: () => setState(() {
                selected = e.$2;
                error = null;
                field.clear();
              }),
            ),
        Text('Ví dụ “$example”'),
        TextField(
          controller: field,
          hintLocales: const [Locale('vi', 'VN')],
          enableIMEPersonalizedLearning: false,
          autocorrect: false,
          maxLength: 160,
          enabled: entries == null || selected != null,
          decoration: InputDecoration(
            labelText: 'Nhập yêu cầu',
            errorText: error,
            errorMaxLines: 3,
          ),
        ),
        const Text(
          'Kiểm tra bản nháp bên dưới. Chỉ ghi sau khi xác nhận trên màn hình này.',
        ),
        OutlinedButton(
          onPressed: entries != null && selected == null ? null : stage,
          child: const Text('Tạo bản nháp'),
        ),
      ],
    );
  }
}
