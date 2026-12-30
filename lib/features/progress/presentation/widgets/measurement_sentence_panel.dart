import 'package:flutter/material.dart';

import '../../application/measurement_sentence.dart';
import '../../domain/progress.dart';
import 'progress_day_label.dart';
import 'progress_display.dart';

class MeasurementSentencePanel extends StatefulWidget {
  const MeasurementSentencePanel({
    super.key,
    required this.today,
    required this.fill,
  });
  final ProgressDate today;
  final String? Function(MeasurementSuggestion) fill;

  @override
  State<MeasurementSentencePanel> createState() =>
      _MeasurementSentencePanelState();
}

class _MeasurementSentencePanelState extends State<MeasurementSentencePanel> {
  final _field = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _fill() {
    if (!mounted) return;
    try {
      final error = widget.fill(readMeasurement(_field.text, widget.today));
      if (!mounted) return;
      if (error == null) _field.clear();
      setState(() => _error = error);
    } on FormatException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) => ExpansionTile(
    key: const Key('measurement-sentence-toggle'),
    shape: const Border(),
    title: const Text('Gõ nhanh số đo'),
    leading: const Icon(Icons.edit_note_rounded),
    expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ProgressDayLabel('Hôm nay · ${widget.today.displayDay}'),
      TextField(
        key: const Key('measurement-sentence'),
        controller: _field,
        autocorrect: false,
        hintLocales: const [Locale('vi', 'VN')],
        enableIMEPersonalizedLearning: false,
        minLines: 2,
        maxLines: 4,
        maxLength: 160,
        onChanged: (_) => setState(() => _error = null),
        decoration: InputDecoration(
          hintText: 'Mình vừa cân được 70 ký rưỡi',
          hintMaxLines: 5,
          errorText: _error,
          errorMaxLines: 6,
          counterText: '',
        ),
      ),
      const SizedBox(height: 8),
      Text(
        'Bạn cũng có thể gõ “Hôm nay vòng eo mình là 80 phân”.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      const SizedBox(height: 8),
      OutlinedButton(
        key: const Key('measurement-sentence-fill'),
        onPressed: _field.text.trim().isEmpty ? null : _fill,
        child: const Text('Điền vào biểu mẫu'),
      ),
    ],
  );
}
