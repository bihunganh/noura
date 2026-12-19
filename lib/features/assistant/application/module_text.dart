import '../../progress/domain/progress.dart';
import '../../workout/domain/workout.dart';
import '../domain/assistant_action.dart';
import 'vietnamese_draft.dart';

String _sentence(String text) {
  if (text.runes.length > 160 || RegExp(r'[?？]').hasMatch(text)) {
    throw const FormatException();
  }
  return normalizeVietnameseDraft(text).replaceFirst(RegExp(r'[.!]$'), '');
}

/// The exercise is selected separately, never inferred from a model response.
WorkingSetInput parseSetSentence(String text, WorkoutLoadMode mode) {
  final match = RegExp(
    r'^(?:them|ghi) (?:1 |mot )?(?:hiep chinh|working set)(?: voi muc ta| voi ta)?(?: (\d+(?:[.,]\d+)?) *(?:kg|ky|ki)(?: *[x×]| moi lan)?)? (\d+) (?:lan|cai|reps?)$',
  ).firstMatch(_sentence(text));
  if (match == null) throw const FormatException();
  final load = match[1];
  return WorkingSetInput(
    repetitions: match[2]!,
    mode: mode,
    load: load == null ? null : WorkoutLoad.parse(load.replaceAll(',', '.')),
  );
}

/// Civil date, without converting the phone clock into the owner's calendar.
WeightInput parseWeightSentence(String text) {
  final match = RegExp(
    r'^(?:ghi|them|nhap) (?:can nang )?(\d+(?:[.,]\d+)?) *(?:kg|ky|ki)( ruoi)? (?:vao )?ngay (\d{1,2})/(\d{1,2})/(\d{4})$',
  ).firstMatch(_sentence(text));
  if (match == null) throw const FormatException();
  final date = [
    match[5]!,
    match[4]!.padLeft(2, '0'),
    match[3]!.padLeft(2, '0'),
  ].join('-');
  final amount = match[1]!.replaceAll(',', '.');
  final half = match[2] != null;
  if (half && amount.contains('.')) throw const FormatException();
  return WeightInput(ProgressDate.parse(date), half ? '$amount.5' : amount);
}
