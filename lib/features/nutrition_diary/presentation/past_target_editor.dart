import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/application/auth_controller.dart';
import '../../auth/domain/auth_models.dart';
import '../../progress_review/application/review_providers.dart';
import '../../progress_review/domain/nutrition_adherence.dart';
import '../application/daily_goal_provider.dart';
import '../data/past_targets.dart';

class PastTargetButton extends ConsumerWidget {
  const PastTargetButton({super.key, required this.date, required this.goal});
  final String date;
  final DailyGoal? goal;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(pastTargetsProvider) == null) return const SizedBox.shrink();
    return Align(
      alignment: Alignment.centerRight,
      child: TextButton.icon(
        icon: const Icon(Icons.history),
        label: Text(
          goal?.historical == true
              ? 'Sửa mục tiêu đã bổ sung'
              : 'Mục tiêu ngày trước',
        ),
        onPressed: () {
          final session = ref.read(authControllerProvider).session;
          if (!session.onboardingComplete || session.userId == null) return;
          showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            useSafeArea: true,
            showDragHandle: true,
            builder: (_) =>
                PastTargetEditor(session: session, date: date, goal: goal),
          );
        },
      ),
    );
  }
}

class PastTargetEditor extends ConsumerStatefulWidget {
  const PastTargetEditor({
    super.key,
    required this.session,
    required this.date,
    this.goal,
  });
  final AuthSessionState session;
  final String date;
  final DailyGoal? goal;
  @override
  ConsumerState<PastTargetEditor> createState() => _PastTargetEditorState();
}

class _PastTargetEditorState extends ConsumerState<PastTargetEditor> {
  final yesterday = DateTime.parse(goalDay(DateTime.now(), -1));
  late final selected = DateTime.parse(widget.date);
  late DateTimeRange range = DateTimeRange(start: initial, end: initial);
  DateTime get initial => selected.isAfter(yesterday) ? yesterday : selected;
  late final energy = TextEditingController(
    text: widget.goal?.historical == true
        ? widget.goal!.calories.toString()
        : '',
  );
  late final protein = TextEditingController(
    text: widget.goal?.historical == true
        ? widget.goal!.protein.toString()
        : '',
  );
  String? error;
  bool busy = false;
  bool get current =>
      mounted &&
      identical(ref.read(authControllerProvider).session, widget.session);
  String iso(DateTime d) => d.toIso8601String().substring(0, 10);
  String label(DateTime d) => iso(d).split('-').reversed.join('/');
  String get period => range.start == range.end
      ? label(range.start)
      : '${label(range.start)} – ${label(range.end)}';
  @override
  void dispose() {
    energy.dispose();
    protein.dispose();
    super.dispose();
  }

  Future<void> dates() async {
    FocusScope.of(context).unfocus();
    final next = await showDateRangePicker(
      context: context,
      firstDate: DateTime(1900),
      lastDate: yesterday,
      initialDateRange: range,
      helpText: 'Chọn từ 1 đến 90 ngày',
      saveText: 'Chọn',
      confirmText: 'Chọn',
      fieldStartLabelText: 'Từ ngày',
      fieldEndLabelText: 'Đến ngày',
      cancelText: 'Hủy',
    );
    if (next == null || !current) return;
    setState(() {
      if (next.duration.inDays >= 90) {
        error = 'Hãy chọn tối đa 90 ngày mỗi lần.';
        return;
      }
      range = next;
      error = null;
    });
  }

  Future<void> submit(bool clear) async {
    if (!current || busy) return;
    final service = ref.read(pastTargetsProvider);
    if (service == null) return;
    final owner = widget.session.userId!;
    final k = int.tryParse(energy.text), p = int.tryParse(protein.text);
    if (!clear && !validPastAmounts(k ?? 0, p ?? 0)) {
      setState(
        () => error =
            'Nhập 1–10.000 kcal và 1–1.000 g đạm. Năng lượng từ đạm (4 kcal/g) không thể vượt tổng kcal.',
      );
      return;
    }
    FocusScope.of(context).unfocus();
    final start = iso(range.start), end = iso(range.end);
    setState(() {
      busy = true;
      error = null;
    });
    void refresh() {
      if (!current) return;
      ref.invalidate(diaryGoalProvider);
      ref.invalidate(diaryWeekGoalProvider);
      ref.invalidate(reviewAppHostProvider);
    }

    try {
      final before = await service
          .preview(owner, start, end)
          .timeout(const Duration(seconds: 12));
      if (!mounted || !current) return;
      if (clear && before.isEmpty) {
        setState(() => error = 'Khoảng này chưa có mục tiêu bổ sung.');
        return;
      }
      if (clear || before.isNotEmpty) {
        final yes = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(
              clear ? 'Bỏ mục tiêu bổ sung?' : 'Thay mục tiêu đã bổ sung?',
            ),
            content: Text(
              clear
                  ? '$period\nBỏ ${before.length} ngày đã bổ sung. Mục tiêu gốc sẽ hiện lại nếu có.'
                  : '$period\nÁp dụng $k kcal và $p g đạm mỗi ngày. Khoảng này có ${before.length} ngày đã bổ sung trước đó.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Hủy'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(clear ? 'Bỏ bổ sung' : 'Thay mục tiêu'),
              ),
            ],
          ),
        );
        if (yes != true || !current) return;
      }
      await service
          .save(owner, start, end, before, clear ? null : k, clear ? null : p)
          .whenComplete(refresh)
          .timeout(const Duration(seconds: 15));
      if (!mounted || !current) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            clear
                ? 'Đã bỏ mục tiêu bổ sung · $period'
                : 'Đã lưu mục tiêu · $period',
          ),
        ),
      );
    } on GoalRevisionConflict {
      if (current) {
        refresh();
        setState(
          () => error =
              'Mục tiêu vừa thay đổi trên thiết bị khác. Hãy kiểm tra lại.',
        );
      }
    } catch (_) {
      if (current) {
        refresh();
        setState(
          () => error =
              'Chưa xác nhận được kết quả. Hãy tải lại Nhật ký trước khi thử lại.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget field(TextEditingController c, String text, int length) => TextField(
    controller: c,
    enabled: !busy,
    keyboardType: TextInputType.number,
    inputFormatters: [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(length),
    ],
    decoration: InputDecoration(
      labelText: text,
      border: const OutlineInputBorder(),
    ),
  );
  @override
  Widget build(BuildContext context) {
    if (!identical(ref.watch(authControllerProvider).session, widget.session)) {
      return const SafeArea(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('Phiên đã thay đổi. Hãy đóng bảng này.'),
        ),
      );
    }
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Mục tiêu ngày trước',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            const Text(
              'Chọn một ngày hoặc khoảng thời gian đã qua. Nhật ký và Tổng kết sẽ dùng các mức này. Mục tiêu hôm nay không đổi.',
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: busy ? null : dates,
              icon: const Icon(Icons.date_range),
              label: Text(period),
            ),
            const SizedBox(height: 14),
            field(energy, 'Năng lượng mỗi ngày (kcal)', 5),
            const SizedBox(height: 14),
            field(protein, 'Chất đạm mỗi ngày (g)', 4),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: busy ? null : () => submit(false),
              child: Text(
                busy
                    ? 'Đang kiểm tra…'
                    : 'Lưu cho ${range.duration.inDays + 1} ngày',
              ),
            ),
            TextButton(
              onPressed: busy ? null : () => submit(true),
              child: const Text('Bỏ mục tiêu đã bổ sung'),
            ),
          ],
        ),
      ),
    );
  }
}
