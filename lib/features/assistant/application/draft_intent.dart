import 'dart:math' as math;

import '../../workout/application/workout_guide_data.dart';
import 'action_ambiguity.dart';
import 'review_assistant.dart' show foldVietnamese;

/// A small nearest-neighbour text classifier for the two Vietnamese editors.
/// Only the fixed, synthetic examples participate in fitting the model.
/// A vote can prompt for clarification, never supply a name, dose or quantity.
enum DraftIntent { food, workout, uncertain, other }

final class DraftIntentModel {
  static final instance = DraftIntentModel._();
  static const _examples = {
    DraftIntent.food: [
      'sáng mình ăn cơm với trứng',
      'tôi ăn bánh mì kẹp thịt',
      'ăn hai quả chuối sau khi tập',
      'bữa sáng một củ khoai lang',
      'ăn trưa có thịt gà và rau',
      'thêm bữa phụ chuối chín',
      'một tô phở bò',
      'mình uống sữa tươi',
      'vừa dùng một chén cơm',
      'bữa 2 hôm qua 100 g ức gà',
      'hôm nay ăn 2 lạng cá',
      'ghi 120 gam thịt bò',
      'ăn nửa ký thịt gà',
      'cơm trắng 200 gram',
      'cho mình một bát bún',
      'đã ăn một phần bánh',
      'bữa tối ăn cơm gạo trắng nấu chín',
      'mình ăn hết đĩa trái cây',
    ],
    DraftIntent.workout: [
      'buổi tập ngực hôm nay',
      'mình vừa tập hít đất',
      'tôi tập chống đẩy 2 hiệp',
      'đẩy ngực với thanh đòn 60 kg',
      'squat 3 hiệp mỗi hiệp 8 lần',
      'gánh đùi 10 lần',
      'ghi buổi tập chân và vai',
      'hôm qua mình nâng tạ 3 hiệp',
      'tập bụng gập bụng 12 lần',
      'tập kéo xô 40 ký',
      'chạy bộ 20 phút',
      'kéo xà đơn 4 hiệp',
      'tập đẩy tạ 60 cân 8 cái',
      'bench press 3 set 8 reps',
      'tập lưng xô',
      'deadlift 5 lần 70 kg',
      'tôi tập tay trước với tạ đơn',
      'đã tập 3 hiệp mỗi hiệp 6 lần',
    ],
    DraftIntent.other: [
      'tôi nên ăn bao nhiêu',
      'tôi nên tập gì',
      'tư vấn cách giảm cân',
      'giúp mình lên thực đơn',
      'lập kế hoạch tập luyện',
      'hôm nay ăn gì nhỉ',
      'bao nhiêu calo',
      'lịch tập tuần tới',
      'mình định ăn',
      'chưa tập bài này',
      'ngày mai sẽ tập',
      'xem lịch sử',
      'xóa dữ liệu',
      'tôi nặng 70 kg',
    ],
  };

  final _idf = <String, double>{};
  final _rows = <(DraftIntent, Map<String, double>)>[];
  DraftIntentModel._() {
    final samples = [
      for (final entry in _examples.entries)
        for (final text in entry.value) (entry.key, _features(text)),
    ];
    for (final (_, terms) in samples) {
      for (final word in terms) {
        _idf[word] = (_idf[word] ?? 0) + 1;
      }
    }
    _idf.updateAll((_, n) => math.log((samples.length + 1) / (n + 1)) + 1);
    for (final (intent, terms) in samples) {
      _rows.add((intent, _vector(terms)));
    }
  }

  Set<String> _features(String text) {
    final words = foldVietnamese(text)
        .replaceAll(RegExp('[0-9]+([.,][0-9]+)?'), ' # ')
        .split(RegExp('[^a-z#]+'))
        .where(
          (s) =>
              s.isNotEmpty &&
              !const {
                'toi',
                'minh',
                'da',
                'vua',
                'hom',
                'nay',
                'qua',
                'cho',
                'ghi',
                'them',
              }.contains(s),
        )
        .toList();
    return {
      ...words,
      for (var i = 1; i < words.length; i++) '${words[i - 1]} ${words[i]}',
    };
  }

  Map<String, double> _vector(Set<String> words) {
    final v = {
      for (final w in words)
        if (_idf.containsKey(w)) w: _idf[w]! * (w == '#' ? 0.25 : 1),
    };
    final norm = math.sqrt(v.values.fold<double>(0, (n, x) => n + x * x));
    if (norm > 0) v.updateAll((_, x) => x / norm);
    return v;
  }

  // "10kg x 10" shares most of its statistical features with body weight.
  // A known name plus a load is stronger evidence. This only routes
  // the draft. The parser still checks the live catalog, side, units and limits.
  static final _exerciseNames = {
    for (final guide in workoutGuides.values)
      for (final label in [
        guide.name,
        guide.english,
        ...guide.aliases.split(', '),
      ])
        if (label.isNotEmpty) foldVietnamese(label),
  };
  static final _namedLoad = RegExp(
    r'\s+\d+(?:[.,]\d+)?\s*(?:kg|ky|ki)(?=\b|x\d)',
  );
  static final _leadIn = RegExp(
    r'^(?:(?:hom nay|toi|minh|em|da(?! chan\b)|vua|tap|ghi|them|buoi tap|bai) )+',
  );

  DraftIntent predict(String text, {Iterable<String> workoutNames = const []}) {
    final folded = foldVietnamese(text);
    final load = _namedLoad.firstMatch(folded);
    if (load != null && !uncertainAction(folded)) {
      final name = folded
          .substring(0, load.start)
          .replaceFirst(_leadIn, '')
          .replaceFirst(RegExp(r' (?:ben trai|ben phai|hai ben)$'), '');
      if (name.isNotEmpty &&
          (_exerciseNames.contains(name) ||
              workoutNames.any((label) => foldVietnamese(label) == name))) {
        return DraftIntent.workout;
      }
    }
    final v = _vector(_features(text));
    final votes = <DraftIntent, double>{};
    for (final (intent, row) in _rows) {
      final similarity = row.entries.fold<double>(
        0,
        (s, e) => s + e.value * (v[e.key] ?? 0),
      );
      votes[intent] = math.max(votes[intent] ?? 0, similarity);
    }
    final rank = votes.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    if (rank.first.value < 0.46 || rank.first.value - rank[1].value < 0.12) {
      return DraftIntent.uncertain;
    }
    return rank.first.key;
  }
}

String? draftClarification(
  String raw, {
  required bool workout,
  Iterable<String> workoutNames = const [],
}) {
  final s = foldVietnamese(raw);
  if (s.isEmpty || raw.length > 500) {
    return 'Hãy nhập nội dung ngắn hơn để xem lại.';
  }
  if (uncertainAction(s) ||
      RegExp(
        r'\b(khong (an|tap|ghi|them|phai|luu)|chua (an|tap)|dung (ghi|them|luu)|huy|xoa|ngay mai|du dinh|dinh (an|tap)|se (an|tap)|nen (an|tap)|bao nhieu|ke hoach|neu|hoac)\b',
      ).hasMatch(s) ||
      s.contains('?')) {
    return 'Bạn muốn ghi lại điều đã làm? Hãy kiểm tra câu vừa nhập. Chưa có gì được lưu.';
  }
  if ((RegExp(r'\b(?:hiep|reps?|chong day|hit dat|squat)\b').hasMatch(s) ||
          RegExp(r'\d\s*(?:kg|ky|ki)\s*[x×]\s*\d').hasMatch(s)) &&
      RegExp(r'\b(?:an|uong|bua|chen com|bat com)\b').hasMatch(s)) {
    return 'Hãy tách phần ăn và phần tập để kiểm tra từng bản nháp. Chưa có gì được lưu.';
  }
  final predicted = DraftIntentModel.instance.predict(
    raw,
    workoutNames: workoutNames,
  );
  if (predicted == DraftIntent.other) {
    return workout
        ? 'Thử nhập “Barbell Curl 10 kg × 10”. Chưa có gì được lưu.'
        : 'Hãy mô tả món và lượng bạn đã ăn. Chưa có gì được lưu.';
  }
  if (workout &&
      predicted == DraftIntent.food &&
      !RegExp(r'\b(hiep|tap|reps|set)\b').hasMatch(s)) {
    return 'Có vẻ đây là bữa ăn. Bạn có thể ghi ở mục Thêm món ăn.';
  }
  if (!workout &&
      predicted == DraftIntent.workout &&
      !RegExp(r'\b(an|bua|gam|gram|g)\b').hasMatch(s)) {
    return 'Có vẻ đây là một buổi tập. Bạn có thể ghi ở mục Tập luyện.';
  }
  return null;
}
