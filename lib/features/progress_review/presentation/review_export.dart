import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../assistant/domain/assistant_scope.dart';
import '../../progress/domain/progress.dart';
import '../../workout/domain/workout.dart';
import '../application/review_app_host.dart';
import '../domain/progress_review.dart';

/// Only the current Review projection. No internal IDs, object paths, proofs,
/// user identifiers, arbitrary diary notes or raw media.
String reviewJson(AssistantScope scope, {bool details = false}) {
  scope.requireCurrent();
  final c = scope.controller, s = scope.selection;
  final n = c.nutrition.value,
      w = c.workout.value,
      p = c.progress.value?.snapshot;
  if (n == null ||
      w == null ||
      p == null ||
      p.ownerId != s.owner ||
      w.ownerId != s.owner ||
      scope.lease.owner != s.owner ||
      p.range.key != s.range.key) {
    throw StateError('Incomplete review');
  }
  final a = n.adherence;
  final rows = details ? c.exportRows(c.currentRequest!) : null;
  if (rows != null &&
      (rows.meals.any(
            (m) =>
                m.ownerId != s.owner ||
                !s.range.contains(ProgressDate.parse(m.date)),
          ) ||
          rows.sessions.any(
            (session) =>
                session.ownerId != s.owner ||
                !s.range.contains(ProgressDate.parse(session.date.value)),
          ) ||
          p.phases.any((phase) => phase.ownerId != s.owner))) {
    throw StateError('Review changed');
  }
  scope.requireCurrent();
  return const JsonEncoder.withIndent('  ').convert({
    'format': details ? 'noura.review.v2' : 'noura.review.v1',
    if (rows != null)
      'details': {
        'diary': [
          for (final meal in rows.meals)
            {
              'day': meal.date,
              'meal': meal.meal.name,
              'food': meal.foodName,
              'grams': meal.grams.decimal,
              'totals_kcal_and_grams': meal.nutrition.toJson(),
            },
        ],
        'completed_workouts': [
          for (final session in rows.sessions)
            if (session.status == WorkoutStatus.completed)
              {
                'day': session.date.value,
                'exercises': [
                  for (final exercise in session.exercises)
                    {
                      'name': exercise.displayName,
                      'side': exercise.side.name,
                      'load_mode': exercise.mode.name,
                      'sets': [
                        for (final set in exercise.sets)
                          {
                            'kind': set.kind.name,
                            'performed': set.performed,
                            'reps': set.reps,
                            'load_kg': set.load?.decimal,
                          },
                      ],
                    },
                ],
              },
        ],
        'phases': [
          for (final phase in p.phases)
            if (!phase.deleted &&
                phase.range.start.value.compareTo(s.range.end.value) <= 0 &&
                phase.range.end.value.compareTo(s.range.start.value) >= 0)
              {
                'name': phase.name,
                'from': phase.range.start.value,
                'to': phase.range.end.value,
                'version': phase.version,
              },
        ],
      },
    'from': s.range.start.value,
    'to': s.range.end.value,
    'selected_phase': s.phase?.name,
    'nutrition': {
      'as_of': c.nutrition.loadedAt!.toUtc().toIso8601String(),
      'logged_days': n.loggedDays,
      'selected_days': n.selectedDays,
      'totals_kcal_and_grams': n.totals.toJson(),
      'goal_band_percent': 10,
      'days_in_band': a == null
          ? null
          : {
              'kcal': a.energy.hits,
              'kcal_days': a.energy.days,
              'protein': a.protein.hits,
              'protein_days': a.protein.days,
            },
    },
    'workout': {
      'as_of': c.workout.loadedAt!.toUtc().toIso8601String(),
      'completed': w.sessionCount,
      'working_sets': w.workingSets,
      'volume_kg_reps': w.externalVolumeDecimal,
    },
    'progress': {
      'as_of': c.progress.loadedAt!.toUtc().toIso8601String(),
      'metrics': [
        for (final m in p.metrics)
          if (!m.deleted && s.range.contains(m.date))
            {
              'date': m.date.value,
              'kg': m.weight?.decimal,
              'waist_cm': m.waist?.decimal,
            },
      ],
      'photo_dates_only': {
        for (final f in p.photos)
          if (f.state == ProgressPhotoState.ready && s.range.contains(f.date))
            f.date.value,
      }.toList()..sort(),
    },
  });
}

class ReviewExport extends StatefulWidget {
  const ReviewExport({
    super.key,
    required this.host,
    required this.request,
    this.onInterrupted,
  });
  final ReviewAppHost host;
  final ReviewRequest request;
  final VoidCallback? onInterrupted;
  @override
  State<ReviewExport> createState() => _ExportState();
}

class _ExportState extends State<ReviewExport> {
  static const channel = MethodChannel('noura/review_export');
  bool busy = false;
  Future<void> save() async {
    if (busy || !widget.host.current) return;
    setState(() => busy = true);
    var picked = false;
    final onInterrupted = widget.onInterrupted;
    try {
      final scope = AssistantScope(
        widget.host.controller,
        widget.host.capture(widget.request),
      );
      var details = false;
      final allowed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Lưu bản tổng kết cá nhân?'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Tệp JSON gồm tổng dinh dưỡng, tập luyện, tên giai đoạn đã chọn, số đo và ngày có ảnh. Không chứa ảnh. Chọn thư mục riêng trên máy. Tệp nằm ngoài NOURA và vẫn còn sau khi đăng xuất.',
              ),
              StatefulBuilder(
                builder: (context, update) => CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Kèm chi tiết từng món và buổi tập'),
                  subtitle: const Text(
                    'Gồm tên món, lượng ăn, các hiệp của buổi hoàn tất và giai đoạn giao với khoảng đã chọn.',
                  ),
                  value: details,
                  onChanged: (v) => update(() => details = v ?? false),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Chọn nơi lưu'),
            ),
          ],
        ),
      );
      if (!mounted || allowed != true || !scope.current) return;
      final json = reviewJson(scope, details: details);
      if (json.length > 262144) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Tệp quá lớn. Chọn ít ngày hơn hoặc bỏ chi tiết.'),
          ),
        );
        return;
      }
      picked = await channel.invokeMethod<bool>('choose') == true;
      if (!picked) return;
      if (!mounted || !scope.current) {
        // ACTION_CREATE_DOCUMENT may already have created an empty file.
        // The old request must never write to it after a session refresh.
        onInterrupted?.call();
        return;
      }
      scope.requireCurrent();
      final saved = await channel.invokeMethod<bool>('write', json);
      if (saved != true) throw StateError('Export failed');
      if (mounted && scope.current) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Đã lưu bản tổng kết JSON.')),
        );
      }
    } catch (_) {
      if (mounted && widget.host.current) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Không thể lưu. Hãy kiểm tra nơi lưu và tải lại Tổng kết.',
            ),
          ),
        );
      }
    } finally {
      if (picked) {
        try {
          await channel.invokeMethod<void>('release');
        } catch (_) {}
      }
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.host.controller;
    if (kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android ||
        !const bool.fromEnvironment('NOURA_M5_WAIT_FOR_ISSUE') ||
        c.nutrition.value == null ||
        c.workout.value == null ||
        c.progress.value == null) {
      return const SizedBox.shrink();
    }
    return TextButton.icon(
      onPressed: busy ? null : save,
      icon: const Icon(Icons.save_alt),
      label: const Text('Lưu báo cáo vào máy'),
    );
  }
}
