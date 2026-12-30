import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/vi_format.dart';
import '../../../core/theme/app_colors.dart';
import '../../nutrition_diary/presentation/food_mass_picker.dart';
import '../../auth/application/auth_controller.dart';
import '../../auth/domain/auth_models.dart';
import '../data/private_food_gateway.dart';
import '../domain/private_food.dart';
import '../domain/food_diary.dart';
import '../domain/barcode_shortcut.dart';

class PrivateFoodEditor extends ConsumerStatefulWidget {
  const PrivateFoodEditor({
    super.key,
    required this.onClose,
    required this.onSearch,
    required this.onTop,
    this.selection,
    this.prefill,
    this.initialCode = '',
    this.initialName = '',
  });
  final VoidCallback onClose, onTop;
  final ValueChanged<String> onSearch;
  final NutritionFoodSelection? selection;
  final Map<String, String>? prefill;
  final String initialCode, initialName;
  @override
  ConsumerState<PrivateFoodEditor> createState() => _PrivateFoodEditorState();
}

class _PrivateFoodEditorState extends ConsumerState<PrivateFoodEditor> {
  static const labels = {
    'name': 'Tên món',
    'brand': 'Nhãn hiệu (nếu có)',
    'label': 'Tên khẩu phần',
    'grams': 'Khối lượng ăn được (g)',
    'kcal': 'Năng lượng (kcal)',
    'protein': 'Chất đạm (g)',
    'carb': 'Tinh bột và đường (g)',
    'fat': 'Chất béo (g)',
    'code': 'Mã vạch (nếu có)',
  };
  final fields = {for (final key in labels.keys) key: TextEditingController()};
  String value(String key) => fields[key]!.text.trim();
  String number(String key) => value(key).replaceAll(',', '.');
  bool busy = false, uncertain = false, done = false;
  String? error, scanError;
  bool scanning = false;
  PrivateFood? initial, preview;
  bool per100 = false;
  final _drafts = <bool, Map<String, String>>{};
  String _inputNumber(String v) => v
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '')
      .replaceAll('.', ',');
  String _format(String n) =>
      viNumber(n.contains('.') ? _inputNumber(n).replaceAll(',', '.') : n);
  String? get owner {
    final a = ref.read(authControllerProvider).session;
    return a.status == AuthStatus.signedInComplete &&
            ref.read(authenticationGatewayProvider).currentSession?.userId ==
                a.userId
        ? a.userId
        : null;
  }

  @override
  void initState() {
    super.initState();
    fields['name']!.text = widget.initialName;
    fields['code']!.text = widget.initialCode;
    fields['label']!.text = '1 phần';
    widget.prefill?.forEach((key, text) => fields[key]!.text = text);
    if (widget.selection != null) {
      busy = true;
      Future.microtask(_load);
    }
  }

  @override
  void dispose() {
    for (final field in fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    final who = owner;
    if (who == null) {
      setState(() {
        error = 'Hãy đăng nhập lại.';
        busy = false;
      });
      return;
    }
    try {
      final v = await ref
          .read(privateFoodPortProvider)!
          .read(who, widget.selection!);
      if (!mounted || owner != who) return;
      initial = v;
      per100 = !v.byServing;
      fields['name']!.text = v.name;
      fields['brand']!.text = v.brand;
      fields['label']!.text = v.label;
      fields['grams']!.text = v.label.isEmpty
          ? ''
          : (v.grams.contains('.') ? _inputNumber(v.grams) : v.grams);
      fields['code']!.text = v.code;
      for (final k in FoodNutrition.keys) {
        fields[k]!.text = _inputNumber(v.values.values[k]!.decimal);
      }
    } catch (_) {
      if (mounted) {
        error = 'Không mở được món của tôi. Hãy quay lại và tìm lại món.';
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _scanCode() async {
    final who = owner;
    if (who == null || busy || scanning || preview != null) return;
    FocusScope.of(context).unfocus();
    final auth = ref.read(authControllerProvider).session;
    final original = fields['code']!.text;
    bool current() =>
        mounted &&
        owner == who &&
        preview == null &&
        fields['code']!.text == original &&
        identical(auth, ref.read(authControllerProvider).session);
    setState(() {
      scanning = true;
      scanError = null;
    });
    try {
      final code = await const MethodChannel(
        'noura/barcode',
      ).invokeMethod<String>('scan');
      if (!current() || code == null) return;
      if (canonicalGtin(code) == null) {
        scanError = 'Mã chưa hợp lệ. Quét lại hoặc nhập tay.';
      } else {
        fields['code']!.text = code.trim().replaceAll(' ', '');
      }
    } on PlatformException catch (e) {
      if (current()) {
        scanError = e.code == 'denied'
            ? 'Chưa có quyền dùng camera. Bạn có thể nhập mã bằng tay.'
            : 'Chưa quét được mã. Quét lại hoặc nhập tay.';
      }
    } catch (_) {
      if (current()) {
        scanError = 'Không mở được camera. Bạn có thể nhập mã bằng tay.';
      }
    } finally {
      if (mounted) setState(() => scanning = false);
    }
  }

  void _review() {
    FocusScope.of(context).unfocus();
    final code = value('code').replaceAll(' ', '');
    String? issue;
    if (value('name').isEmpty) {
      issue = 'Hãy đặt tên cho món.';
    } else if (code.isNotEmpty && canonicalGtin(code) == null) {
      issue = 'Kiểm tra lại dãy số trên mã vạch.';
    } else if (!per100 && value('label').isEmpty) {
      issue = 'Hãy đặt tên cho một phần, ví dụ “1 hũ”.';
    } else if (per100 && (value('label').isEmpty != value('grams').isEmpty)) {
      issue = 'Điền cả tên và khối lượng khẩu phần hoặc để trống cả hai.';
    } else if (FoodNutrition.keys.any((k) => value(k).isEmpty)) {
      issue =
          'Nhập đủ năng lượng và ba chất theo nhãn. Chỉ nhập 0 khi nhãn ghi 0.';
    }
    if (issue == null) {
      try {
        preview = PrivateFood(
          name: value('name'),
          brand: value('brand'),
          code: code,
          label: value('label'),
          grams: per100 && value('label').isEmpty ? '100' : number('grams'),
          values: FoodNutrition({
            for (final k in FoodNutrition.keys) k: number(k),
          }),
          byServing: !per100,
          id: initial?.id,
          version: initial?.version,
          otherNames: initial?.otherNames ?? [],
        );
      } on FormatException catch (e) {
        issue = e.message.startsWith('Lượng')
            ? e.message
            : 'Kiểm tra số gam và dinh dưỡng. Dùng số không âm, tối đa 4 chữ số sau dấu phẩy. Khối lượng phải lớn hơn 0 và tối đa 5.000 g.';
      }
    }
    setState(() => error = issue);
    widget.onTop();
  }

  Future<void> _save() async {
    final who = owner, item = preview, port = ref.read(privateFoodPortProvider);
    if (busy ||
        uncertain ||
        done ||
        who == null ||
        item == null ||
        port == null) {
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await port.save(who, item);
      if (!mounted || owner != who) return;
      setState(() => done = true);
    } catch (_) {
      if (!mounted || owner != who) return;
      setState(() {
        uncertain = true;
        error =
            'Chưa xác nhận được kết quả lưu. Hãy tìm lại món trước khi tạo hoặc sửa tiếp.';
      });
    } finally {
      if (mounted) setState(() => busy = false);
    }
    if (mounted) widget.onTop();
  }

  Widget input(String key, {String? hint, int? limit}) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: TextField(
      key: Key('private-$key'),
      controller: fields[key],
      maxLength: limit ?? 120,
      textInputAction: key == 'code'
          ? TextInputAction.done
          : TextInputAction.next,
      keyboardType: key == 'code' ? TextInputType.number : TextInputType.text,
      onChanged: key == 'code'
          ? (_) {
              if (scanError != null) setState(() => scanError = null);
            }
          : null,
      decoration: InputDecoration(
        labelText: labels[key],
        hintText: hint,
        counterText: '',
        errorText: key == 'code' ? scanError : null,
        errorMaxLines: 3,
        suffixIcon: switch (key) {
          'label' => PopupMenuButton<String>(
            key: const Key('private-portion-options'),
            tooltip: 'Chọn tên khẩu phần',
            icon: const Icon(Icons.keyboard_arrow_down_rounded),
            onSelected: (label) {
              FocusScope.of(context).unfocus();
              fields['label']!.text = label;
            },
            itemBuilder: (_) => [
              for (final label in const [
                '1 phần',
                '1 hũ',
                '1 hộp',
                '1 gói',
                '1 chiếc',
                '1 chén',
                '1 tô',
                '1 ly',
              ])
                PopupMenuItem(value: label, child: Text(label)),
            ],
          ),
          'code' => IconButton(
            key: const Key('private-scan'),
            tooltip: 'Quét mã vạch bằng camera',
            onPressed: scanning ? null : _scanCode,
            icon: const Icon(Icons.qr_code_scanner_rounded),
          ),
          _ => null,
        },
      ),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final v = preview, t = Theme.of(context).textTheme;
    void back() {
      if (busy) return;
      if (v != null && !uncertain && !done) {
        setState(() => preview = null);
        widget.onTop();
      } else if (v != null && widget.selection != null) {
        // Even a lost acknowledgement can mean the edit reached the server.
        // Discard the old portion and nutrition before offering another log.
        widget.onSearch(v.name);
      } else {
        widget.onClose();
      }
    }

    return PopScope<void>(
      canPop: false,
      onPopInvokedWithResult: (pop, _) {
        if (!pop) back();
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: busy ? null : back,
              icon: const Icon(Icons.arrow_back),
              label: Text(
                v != null && !done && !uncertain
                    ? 'Sửa thông tin'
                    : 'Quay lại tìm món',
              ),
            ),
          ),
          Text(
            done
                ? 'Đã lưu vào món của tôi'
                : v != null
                ? 'Kiểm tra món của tôi'
                : widget.selection == null
                ? 'Tạo món của tôi'
                : 'Sửa món của tôi',
            style: t.headlineSmall,
          ),
          const SizedBox(height: 8),
          if (error != null)
            Semantics(
              liveRegion: true,
              child: Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (busy)
            const LinearProgressIndicator()
          else if (v != null) ...[
            Card.filled(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(v.name, style: t.titleLarge),
                    if (v.brand.isNotEmpty) Text(v.brand),
                    if (v.code.isNotEmpty) Text('Mã vạch · ${v.code}'),
                    if (v.label.isNotEmpty)
                      Text('${v.label} · ${_format(v.grams)} g'),
                    const Divider(),
                    Text(
                      v.byServing
                          ? 'Dinh dưỡng cho một phần'
                          : 'Dinh dưỡng cho 100 g',
                      style: t.titleMedium,
                    ),
                    for (final k in FoodNutrition.keys)
                      Text(
                        '${labels[k]} · ${_format(v.values.values[k]!.decimal)}',
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (done || uncertain)
              FilledButton(
                key: const Key('private-find'),
                onPressed: () => widget.onSearch(v.name),
                child: const Text('Tìm lại món'),
              )
            else ...[
              const Text(
                'Chỉ tài khoản của bạn dùng được món này. Nhật ký đã ghi giữ nguyên.',
              ),
              const SizedBox(height: 12),
              FilledButton(
                key: const Key('private-save'),
                onPressed: _save,
                child: Text(
                  v.id == null ? 'Lưu vào món của tôi' : 'Lưu thay đổi',
                ),
              ),
            ],
          ] else if (widget.selection == null || initial != null) ...[
            const Text(
              'Nhập theo nhãn dinh dưỡng. Bạn sẽ kiểm tra lại trước khi lưu.',
            ),
            input('name', hint: 'Ví dụ, sữa chua ít đường'),
            if (widget.prefill != null)
              const Text(
                'Khẩu phần ước tính theo mẫu của Viện Dinh dưỡng. Kiểm tra lượng cả tô trước khi lưu.',
              ),
            input('brand'),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              children: [
                for (final mode in [false, true])
                  ChoiceChip(
                    selected: mode == per100,
                    label: Text(mode ? 'Theo 100 g' : 'Theo một phần'),
                    onSelected: (_) {
                      if (per100 == mode) return;
                      setState(() {
                        _drafts[per100] = {
                          for (final k in FoodNutrition.keys)
                            k: fields[k]!.text,
                        };
                        per100 = mode;
                        error = null;
                        for (final k in FoodNutrition.keys) {
                          fields[k]!.text = _drafts[mode]?[k] ?? '';
                        }
                        if (value('grams').isEmpty) {
                          fields['label']!.text = per100 ? '' : '1 phần';
                        }
                      });
                    },
                  ),
              ],
            ),
            if (per100)
              const Text('Có thể để trống cả tên và khối lượng khẩu phần.'),
            input('label', hint: '1 hũ, 1 gói hoặc 1 hộp 180 ml', limit: 80),
            const SizedBox(height: 12),
            Text('Khối lượng ăn được', style: t.titleMedium),
            FoodMassPicker(
              fieldKey: const Key('private-grams'),
              controller: fields['grams']!,
              onChanged: () => setState(() => error = null),
            ),
            const SizedBox(height: 6),
            Text(
              'Với đồ uống, ghi dung tích trong tên khẩu phần và dùng số gam tương ứng trên nhãn. Không tự coi 1 ml là 1 g.',
              style: t.bodySmall,
            ),
            const SizedBox(height: 16),
            Text(
              per100 ? 'Dinh dưỡng trong 100 g' : 'Dinh dưỡng trong một phần',
              style: t.titleMedium,
            ),
            Text(
              'Chạm vào số để nhập chính xác theo nhãn.',
              style: t.bodySmall,
            ),
            const SizedBox(height: 8),
            Material(
              color: AppColors.of(context).surfacePrimary,
              borderRadius: BorderRadius.circular(16),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: Column(
                  children: [
                    for (final key in FoodNutrition.keys) ...[
                      if (key != 'kcal') const Divider(height: 1),
                      _NutritionAmount(
                        name: key,
                        label: labels[key]!,
                        controller: fields[key]!,
                      ),
                    ],
                  ],
                ),
              ),
            ),
            input('code', limit: 18),
            const SizedBox(height: 16),
            FilledButton(
              key: const Key('private-review'),
              onPressed: scanning ? null : _review,
              child: const Text('Kiểm tra món'),
            ),
          ],
        ],
      ),
    );
  }
}

/// A step always follows an explicit tap. Empty fields stay unknown and
/// manually entered fractional digits are preserved without double rounding.
class _NutritionAmount extends StatelessWidget {
  const _NutritionAmount({
    required this.name,
    required this.label,
    required this.controller,
  });
  final String name, label;
  final TextEditingController controller;

  String? _shift(String text, int step) {
    final number = text.trim().replaceAll(',', '.');
    if (number.isEmpty) return step > 0 ? '$step' : null;
    try {
      final units = FoodAmount.parse(number).units + BigInt.from(step * 10000);
      if (units.isNegative) return null;
      final digits = units.toString().padLeft(5, '0');
      final cut = digits.length - 4;
      final fraction = digits.substring(cut).replaceFirst(RegExp(r'0+$'), '');
      final result =
          digits.substring(0, cut) + (fraction.isEmpty ? '' : ',$fraction');
      return result.length <= 14 ? result : null;
    } on FormatException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final energy = name == 'kcal';
    final step = energy ? 10 : 1;
    final unit = energy ? 'kcal' : 'g';
    Widget button(bool increase) => ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, current, _) {
        final next = _shift(current.text, increase ? step : -step);
        return IconButton(
          key: Key('private-$name-${increase ? 'more' : 'less'}'),
          tooltip: '${increase ? 'Tăng' : 'Giảm'} $step $unit · $label',
          onPressed: next == null
              ? null
              : () {
                  FocusScope.of(context).unfocus();
                  controller.text = next;
                },
          color: AppColors.of(context).secondary,
          icon: Icon(
            increase ? Icons.add_circle_outline : Icons.remove_circle_outline,
          ),
        );
      },
    );
    final number = Row(
      children: [
        button(false),
        Expanded(
          child: Semantics(
            label: label,
            child: TextField(
              key: Key('private-$name'),
              controller: controller,
              maxLength: 14,
              textInputAction: TextInputAction.next,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: AppColors.of(context).secondary,
              ),
              decoration: const InputDecoration(
                hintText: '—',
                counterText: '',
                filled: false,
                contentPadding: EdgeInsets.symmetric(vertical: 10),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: UnderlineInputBorder(),
              ),
            ),
          ),
        ),
        button(true),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: LayoutBuilder(
        builder: (context, box) {
          final text = Text(
            label,
            style: Theme.of(context).textTheme.bodyMedium,
          );
          if (box.maxWidth < 288 ||
              MediaQuery.textScalerOf(context).scale(14) > 17) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [text, number],
            );
          }
          return Row(
            children: [
              Expanded(child: text),
              SizedBox(width: 174, child: number),
            ],
          );
        },
      ),
    );
  }
}
