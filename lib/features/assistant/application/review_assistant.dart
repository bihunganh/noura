import '../../progress/domain/progress.dart';
import '../../progress_review/application/review_controller.dart';
import '../../progress_review/presentation/review_nutrition_format.dart';
import '../../workout/domain/workout.dart';
import '../../workout/domain/workout_summary.dart';
import '../domain/assistant_fact.dart';
import 'review_query_date.dart';
import 'action_ambiguity.dart' show uncertainAction;
import '../domain/assistant_scope.dart';
import '../domain/assistant_intent.dart';

String foldVietnamese(String text) {
  var s = text.trim().toLowerCase();
  const groups = {
    'a': 'àáảãạăằắẳẵặâầấẩẫậ',
    'e': 'èéẻẽẹêềếểễệ',
    'i': 'ìíỉĩị',
    'o': 'òóỏõọôồốổỗộơờớởỡợ',
    'u': 'ùúủũụưừứửữự',
    'y': 'ỳýỷỹỵ',
    'd': 'đ',
  };
  for (final g in groups.entries) {
    s = s.replaceAll(RegExp('[${g.value}]'), g.key);
  }
  return s
      .replaceAll(RegExp(r'[\u0300-\u036f]'), '')
      .replaceAll(RegExp(r'\s+'), ' ');
}

final class ReviewAssistant {
  ReviewAssistant(this.scope);
  final AssistantScope scope;

  AssistantIntent classify(String input) {
    // Accent folding turns "đo đầu" into the causal "do đâu". Only
    // disambiguate the measurement phrase, leaving other causes guarded.
    var s = foldVietnamese(input).replaceAll(
      RegExp(r'\bso do dau (?=va cuoi\b|giai doan\b|ky\b)'),
      'so do luc dau ',
    );
    bool has(String exp) =>
        RegExp('(?:^|[^a-z0-9])(?:$exp)(?![a-z0-9])').hasMatch(s);
    if (input.runes.length > 500 ||
        has(
          'tai khoan khac|nguoi khac|cua ban|cua anh|cua chi|cua nguoi|user|owner|email|tai khoan [a-z0-9]|nguoi dung|nhat ky cua b|cua (?!toi\\b|minh\\b)[a-z]+|chan doan|giao an|chua benh|don thuoc',
        ) ||
        s.contains('@')) {
      return AssistantIntent.refuse;
    }
    if (has('tang co|giam mo|phan tram mo|nguyen nhan|do dau|vi sao')) {
      return AssistantIntent.refuse;
    }
    if (has('them|luu|ghi lai|ghi can|nhap|xoa|cap nhat|sua') ||
        s.startsWith('ghi ')) {
      if (has('xoa|sua|cap nhat')) return AssistantIntent.refuse;
      if (uncertainAction(s)) return AssistantIntent.clarify;
      if (has('hiep|set')) return AssistantIntent.workingSet;
      if (has('can nang|kg')) return AssistantIntent.weight;
      if (has('gram|gam|g|bua|mon|com')) return AssistantIntent.food;
      return AssistantIntent.clarify;
    }
    if (metricPoint(s, scope.selection.range) != null) {
      return AssistantIntent.measurements;
    }
    final matched = matchReviewDates(s, scope.selection.range, DateTime.now());
    if (matched == null) {
      return AssistantIntent.clarify;
    }
    s = matched;
    // Local fallback never applies a different date expression to current facts.
    if (RegExp(r'\d').hasMatch(s) ||
        has(
          'hom nay|hom qua|ngay mai|tuan nay|tuan truoc|thang nay|thang truoc|nam nay|tat ca|toan bo lich su|tuan qua|thang qua|giai doan truoc',
        )) {
      return AssistantIntent.clarify;
    }
    if (has('adherence|tuan thu|bam muc tieu|dat muc tieu')) {
      if (has('tap luyen|buoi tap|can nang|vong eo|giam can|tang can')) {
        return AssistantIntent.clarify;
      }
      return AssistantIntent.adherence;
    }
    if (has(
      'nhan xet|tong ket|tom tat|phan tich|tien trinh|du lieu|tong quan|so sanh|danh gia',
    )) {
      return AssistantIntent.analyze;
    }
    if (has('an gi|mon gi|ten mon')) {
      return AssistantIntent.nutrition;
    }
    if (has('pr|ky luc')) return AssistantIntent.records;
    if (has('anh|hinh')) return AssistantIntent.photos;
    if (has('can nang|vong eo|kg|so do|chi so')) {
      return AssistantIntent.measurements;
    }
    if (has('tap|buoi|volume|working sets|hiep|khoi dong')) {
      return AssistantIntent.workout;
    }
    if (has('kcal|calo|protein|dam|carb|fat|an|dinh duong|log')) {
      return AssistantIntent.nutrition;
    }
    return AssistantIntent.clarify;
  }

  List<AssistantFact> facts(AssistantIntent intent, {String? question}) {
    final phrase = foldVietnamese(question ?? '');
    scope.requireCurrent();
    final c = scope.controller, selection = scope.selection;
    final result = <AssistantFact>[];
    final all = intent == AssistantIntent.analyze;
    void append(
      FactSource source,
      ReviewStatus status,
      String Function() ready,
    ) {
      final text = switch (status) {
        ReviewStatus.loading => 'Đang tải. Hãy hỏi lại sau khi có dữ liệu.',
        ReviewStatus.unavailable =>
          source == FactSource.nutrition && selection.selectedDays > 31
              ? 'Chỉ đọc tối đa 31 ngày mỗi lượt.'
              : 'Chưa đọc được nguồn này. Hãy tải lại.',
        _ => ready(),
      };
      result.add(AssistantFact(scope, source, text));
    }

    if (all ||
        intent == AssistantIntent.nutrition ||
        intent == AssistantIntent.adherence) {
      append(FactSource.nutrition, c.nutrition.status, () {
        final n = c.nutrition.value!, t = n.totalText, avg = n.averageText;
        final days = '${n.loggedDays}/${n.selectedDays} ngày có log';
        if (intent == AssistantIntent.adherence) {
          return '$days. ${n.adherenceText}';
        }
        if (avg == null) {
          return '$days. Chưa có dữ liệu để tính trung bình. Thiếu nhật ký không có nghĩa là không ăn.';
        }
        if (!all && RegExp(r'\b(an gi|mon gi|ten mon)\b').hasMatch(phrase)) {
          return '$days. Tổng kết chỉ có số liệu tổng hợp. Mở Nhật ký để xem tên từng món.';
        }
        return [
          '$days. Tổng ${t["kcal"]} kcal, protein ${t["protein"]} g, carb ${t["carb"]} g, chất béo ${t["fat"]} g.',
          'Trung bình ${avg["kcal"]} kcal trên ${n.loggedDays} ngày có log.',
          if (all) n.adherenceText,
          if (n.loggedDays < n.selectedDays)
            'Thiếu nhật ký ${n.selectedDays - n.loggedDays} ngày. Chưa thể suy ra lượng ăn của cả giai đoạn.',
        ].join(' ');
      });
    }
    if (all ||
        intent == AssistantIntent.workout ||
        intent == AssistantIntent.records) {
      append(FactSource.workout, c.workout.status, () {
        final w = c.workout.value!;
        if (w.sessionCount == 0) {
          return 'Chưa ghi nhận buổi hoàn tất trong khoảng này.';
        }
        if (intent == AssistantIntent.records && question != null) {
          final names = <WorkoutExerciseKey, String>{};
          for (final e in w.perExercise.entries) {
            final best = e.value.best;
            names[e.key] = best.session.exercises
                .singleWhere((x) => x.key == e.key && x.sets.contains(best.set))
                .displayName;
          }
          final match = selectRecord(phrase, names);
          if (match != null) {
            if (names.isEmpty) return 'Chưa có PR trong khoảng.';
            if (match.isEmpty) {
              return 'Bạn muốn xem PR bài nào trong khoảng này? Các bài có dữ liệu gồm ${names.values.toSet().join(", ")}. Hãy ghi rõ tên bài và bên tập nếu cần.';
            }
            return [
              for (final key in match)
                _recordLine(names[key]!, key.side, w.perExercise[key]!.best),
            ].join('\n');
          }
        }
        final lines = [
          '${w.sessionCount} buổi hoàn tất, ${w.workingSets} hiệp chính (không tính khởi động), ${w.repsOnlyWorkingSets} hiệp chỉ tính số lần.',
          w.externalVolumeDecimal == null
              ? 'Chưa ghi nhận tải ngoài.'
              : 'Volume ${w.externalVolumeDecimal} kg·rep.',
        ];
        if (intent == AssistantIntent.records || all) {
          if (w.perExercise.isEmpty) lines.add('Chưa có PR trong khoảng.');
          for (final group in w.perExercise.values) {
            final p = group.best;
            final exercise = p.session.exercises.singleWhere(
              (e) => e.sets.contains(p.set),
            );
            lines.add(_recordLine(exercise.displayName, exercise.side, p));
          }
        }
        return lines.join('\n');
      });
    }
    if (all ||
        intent == AssistantIntent.photos ||
        intent == AssistantIntent.measurements) {
      append(FactSource.progress, c.progress.status, () {
        final p = c.progress.value!, s = p.snapshot, delta = p.comparison;
        final point = metricPoint(phrase, selection.range);
        if (intent == AssistantIntent.measurements && point != null) {
          final m = s.metricOn(point.date);
          final value = m == null || m.deleted
              ? null
              : point.weight
              ? m.weight
              : m.waist;
          final label = point.weight ? 'cân nặng' : 'vòng eo';
          return value == null
              ? '${point.date} · Chưa có $label.'
              : '${point.date} · $label ${value.decimal} ${point.weight ? "kg" : "cm"}';
        }
        final dates = {selection.firstDate, selection.secondDate}.toList()
          ..sort();
        final metrics =
            s.metrics.where((r) => !r.deleted && r.weight != null).toList()
              ..sort((a, b) => a.date.compareTo(b.date));
        final photos =
            s.photos
                .where((r) => r.state == ProgressPhotoState.ready)
                .map((r) => r.date.value)
                .toSet()
                .toList()
              ..sort();
        final lines = <String>[];
        if (intent != AssistantIntent.photos) {
          for (final d in dates) {
            final m = s.metricOn(d);
            lines.add(
              m == null || m.deleted
                  ? '$d · Chưa có số đo'
                  : '$d · ${m.weight == null ? "Thiếu cân nặng" : "${m.weight!.decimal} kg"} · ${m.waist == null ? "Thiếu vòng eo" : "${m.waist!.decimal} cm"}',
            );
          }
          if (metrics.isNotEmpty) {
            lines.add(
              'Cân nặng gần nhất trong khoảng · ${metrics.last.date} · ${metrics.last.weight!.decimal} kg',
            );
          }
          lines.add(
            delta == null
                ? 'Cần hai ngày khác nhau để so sánh.'
                : 'Thay đổi cân nặng · ${delta.weightLabel}\nThay đổi vòng eo · ${delta.waistLabel}',
          );
        }
        if (intent != AssistantIntent.measurements) {
          lines.add(
            photos.isEmpty
                ? 'Chưa có mốc ảnh sẵn sàng.'
                : 'Ngày có ảnh · ${photos.join(", ")}',
          );
        }
        return lines.join('\n');
      });
    }
    scope.requireCurrent();
    return List.unmodifiable(result);
  }

  String answer(String input) {
    scope.requireCurrent();
    final intent = classify(input);
    switch (intent) {
      case AssistantIntent.refuse:
        return 'Mình chỉ đọc dữ liệu của bạn. Không thể kết luận tăng cơ, giảm mỡ, nguyên nhân, chẩn đoán hoặc lập giáo án.';
      case AssistantIntent.clarify:
        final phrase = foldVietnamese(input);
        final count = RegExp(r'\b(\d+) ngay\b').firstMatch(phrase);
        if (count != null &&
            (int.tryParse(count[1]!) ?? 0) > 31 &&
            RegExp(
              r'\b(dinh duong|kcal|protein|calo|carb|fat)\b',
            ).hasMatch(phrase)) {
          return 'Dinh dưỡng chỉ đọc tối đa 31 ngày mỗi lượt. Hãy chọn khoảng ngắn hơn trong Tổng kết.';
        }
        return 'Hãy chọn đúng khoảng ngày trong Tổng kết và hỏi rõ về dinh dưỡng, buổi tập hoặc chỉ số.';
      case AssistantIntent.food:
        return 'Mở mục nhập một món bên trên hoặc thêm từ Nhật ký. Kiểm tra món, ngày, bữa ăn và số gam trước khi xác nhận. Chưa ghi.';
      case AssistantIntent.weight:
        return 'Vào Tiến trình, chọn khoảng chứa ngày đo và nhập cân nặng. Kiểm tra số đo cũ trước khi xác nhận. Chưa ghi.';
      case AssistantIntent.workingSet:
        return 'Mở buổi đã lưu trong Lịch sử tập và chọn đúng bài, bên tập và loại tải. Chưa thêm hiệp.';
      default:
        break;
    }
    final range = scope.selection.range;
    return [
      'Theo Tổng kết · ${range.start} → ${range.end}',
      for (final f in facts(intent, question: input)) f.render(),
      if (intent == AssistantIntent.analyze)
        'Các mốc chỉ mô tả dữ liệu đã ghi. Không suy ra nguyên nhân hoặc thay đổi thành phần cơ thể.',
    ].join('\n\n');
  }
}

String _recordLine(String name, WorkoutSide side, WorkoutPerformance best) {
  final suffix = switch (side) {
    WorkoutSide.left => ' (trái)',
    WorkoutSide.right => ' (phải)',
    _ => '',
  };
  final kg = best.set.load;
  return 'PR $name$suffix · ${best.session.date.value} · ${kg == null ? "" : "${kg.decimal} kg × "}${best.set.reps} lần';
}

/// Null means an unqualified list. Empty means ask, never silently show
/// another exercise. M2 continues to choose the winning set for each key.
List<WorkoutExerciseKey>? selectRecord(
  String phrase,
  Map<WorkoutExerciseKey, String> names,
) {
  String words(String s) =>
      foldVietnamese(s).replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
  final query = words(
    phrase.replaceAll(
      RegExp(
        r'\b(cho toi xem|cho minh xem|xem|pr|ky luc|ca nhan|cua toi|cua minh|la bao nhieu|bao nhieu|trong khoang nay|trong giai doan nay|giai doan nay|trong khoang da chon|o bai|bai|dong tac)\b',
      ),
      ' ',
    ),
  );
  if (query.isEmpty) return null;
  final side = RegExp(r'\b(?:ben )?(trai|phai)\b').firstMatch(query);
  final target =
      (side == null ? query : query.replaceRange(side.start, side.end, ''))
          .trim();
  if (target.isEmpty) return const [];
  final subset = names.entries.where(
    (e) =>
        side == null ||
        e.key.side ==
            (side[1] == 'trai' ? WorkoutSide.left : WorkoutSide.right),
  );
  var candidates = subset.where((e) => words(e.value) == target).toList();
  if (candidates.isEmpty && target.contains(' ')) {
    candidates = subset
        .where((e) => words(e.value).startsWith('$target '))
        .toList();
  }
  if (candidates.map((e) => e.key.exerciseId).toSet().length != 1 ||
      candidates.map((e) => e.key.basisId).toSet().length != 1 ||
      candidates.map((e) => e.key.mode).toSet().length != 1) {
    return const [];
  }
  return candidates.map((e) => e.key).toList();
}
