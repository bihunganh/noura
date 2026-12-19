import 'package:flutter/cupertino.dart' show CupertinoPicker;
import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// A number is returned only after an explicit confirmation. Cancelling never
/// changes a controller. Seeds position the wheels, they are not form values.
Future<String?> pickBodyValue(
  BuildContext context, {
  required String label,
  required String unit,
  required String value,
  required int seedHundredths,
  required int minHundredths,
  required int maxHundredths,
  bool integer = false,
  List<int> choices = const [],
  TransitionBuilder? sheetBuilder,
}) {
  FocusScope.of(context).unfocus();
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) {
      final sheet = _BodyValueSheet(
        label: label,
        unit: unit,
        value: value,
        seed: seedHundredths,
        min: minHundredths,
        max: maxHundredths,
        integer: integer,
        choices: choices,
      );
      return sheetBuilder?.call(context, sheet) ?? sheet;
    },
  );
}

class _BodyValueSheet extends StatefulWidget {
  const _BodyValueSheet({
    required this.label,
    required this.unit,
    required this.value,
    required this.seed,
    required this.min,
    required this.max,
    required this.integer,
    required this.choices,
  });

  final String label;
  final String unit;
  final String value;
  final int seed;
  final int min;
  final int max;
  final bool integer;
  final List<int> choices;

  @override
  State<_BodyValueSheet> createState() => _BodyValueSheetState();
}

class _BodyValueSheetState extends State<_BodyValueSheet> {
  late final TextEditingController _input;
  late final FixedExtentScrollController _whole;
  late final FixedExtentScrollController _tenths;
  late final FixedExtentScrollController _hundredths;
  bool _typing = false;

  int? _parse(String input) {
    final text = input.trim().replaceAll(',', '.');
    if (!RegExp(r'^\d{1,4}(?:\.\d{1,2})?$').hasMatch(text)) return null;
    final parts = text.split('.');
    if (widget.integer && parts.length > 1) return null;
    final units =
        int.parse(parts.first) * 100 +
        (parts.length == 1 ? 0 : int.parse(parts.last.padRight(2, '0')));
    return units < widget.min || units > widget.max ? null : units;
  }

  static String _format(int units) {
    final decimal = units % 100;
    if (decimal == 0) return (units ~/ 100).toString();
    final digits = decimal
        .toString()
        .padLeft(2, '0')
        .replaceFirst(RegExp(r'0$'), '');
    return '${units ~/ 100},$digits';
  }

  @override
  void initState() {
    super.initState();
    final parsed = _parse(widget.value);
    final units = parsed ?? widget.seed;
    _typing = widget.value.isNotEmpty && parsed == null;
    _input = TextEditingController(
      text: _typing ? widget.value : _format(units),
    );
    _whole = FixedExtentScrollController(
      initialItem: units ~/ 100 - widget.min ~/ 100,
    );
    _tenths = FixedExtentScrollController(initialItem: (units ~/ 10) % 10);
    _hundredths = FixedExtentScrollController(initialItem: units % 10);
  }

  @override
  void dispose() {
    _input.dispose();
    _whole.dispose();
    _tenths.dispose();
    _hundredths.dispose();
    super.dispose();
  }

  int get _units =>
      (_whole.selectedItem + widget.min ~/ 100) * 100 +
      (widget.integer
          ? 0
          : _tenths.selectedItem * 10 + _hundredths.selectedItem);

  Widget _wheel(
    FixedExtentScrollController controller,
    String label, {
    int start = 0,
    int count = 10,
    int flex = 1,
  }) => Expanded(
    flex: flex,
    child: Semantics(
      label: label,
      child: CupertinoPicker.builder(
        itemExtent: 50,
        scrollController: controller,
        childCount: count,
        onSelectedItemChanged: (_) {
          if (!_typing && mounted) {
            setState(() => _input.text = _format(_units));
          }
        },
        itemBuilder: (context, i) => Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              (start + i).toString(),
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final value = _parse(_input.text);
    final invalid = value == null;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.label,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Đóng',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (_typing)
                TextField(
                  key: const Key('body-value-keyboard'),
                  autofocus: true,
                  controller: _input,
                  keyboardType: TextInputType.numberWithOptions(
                    decimal: !widget.integer,
                  ),
                  decoration: InputDecoration(
                    labelText: widget.label,
                    suffixText: widget.unit,
                  ),
                  onChanged: (_) => setState(() {}),
                )
              else ...[
                Text(
                  '${_input.text} ${widget.unit}',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    color: AppColors.of(context).secondary,
                  ),
                ),
                SizedBox(
                  height: 182,
                  child: Row(
                    children: [
                      _wheel(
                        _whole,
                        'Phần nguyên',
                        start: widget.min ~/ 100,
                        count: widget.max ~/ 100 - widget.min ~/ 100 + 1,
                        flex: 2,
                      ),
                      if (!widget.integer) ...[
                        const Text(',', style: TextStyle(fontSize: 28)),
                        _wheel(_tenths, 'Phần mười'),
                        _wheel(_hundredths, 'Phần trăm'),
                      ],
                    ],
                  ),
                ),
              ],
              if (!_typing && widget.choices.isNotEmpty)
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 6,
                  children: [
                    for (final choice in widget.choices)
                      ActionChip(
                        label: Text('$choice ${widget.unit}'),
                        onPressed: () => Navigator.pop(context, '$choice'),
                      ),
                  ],
                ),
              if (invalid)
                Text(
                  'Chọn từ ${_format(widget.min)} đến ${_format(widget.max)} ${widget.unit}.',
                  style: TextStyle(color: AppColors.of(context).error),
                ),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                children: [
                  if (!_typing)
                    TextButton.icon(
                      key: const Key('body-value-type'),
                      onPressed: () {
                        _input.selection = TextSelection(
                          baseOffset: 0,
                          extentOffset: _input.text.length,
                        );
                        setState(() => _typing = true);
                      },
                      icon: const Icon(Icons.keyboard_outlined),
                      label: const Text('Nhập số'),
                    ),
                  if (widget.value.isNotEmpty)
                    TextButton(
                      onPressed: () => Navigator.pop(context, ''),
                      child: const Text('Để trống'),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              FilledButton(
                key: const Key('body-value-use'),
                onPressed: invalid
                    ? null
                    : () => Navigator.pop(context, _format(value)),
                child: const Text('Chọn'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<String?> pickJournalDay(
  BuildContext context,
  String label,
  String value, {
  bool localized = false,
}) async {
  FocusScope.of(context).unfocus();
  final parts = value.trim().split('/');
  final iso = parts.length == 3 ? parts.reversed.join('-') : value;
  final seed = DateTime.tryParse(iso);
  final picked = await showDatePicker(
    context: context,
    initialDate: seed != null && seed.year >= 1900 && seed.year <= 2100
        ? seed
        : DateTime.now(),
    firstDate: DateTime(1900),
    lastDate: DateTime(2100, 12, 31),
    helpText: label,
    cancelText: 'Hủy',
    confirmText: 'Chọn',
  );
  if (picked == null) return null;
  final date = picked.toIso8601String().split('T').first;
  return localized ? date.split('-').reversed.join('/') : date;
}
