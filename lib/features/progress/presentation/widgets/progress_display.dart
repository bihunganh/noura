import '../../domain/progress.dart';

/// Display only. Calendar days stay civil dates, with no timezone conversion.
/// Input fields, commands and original confirmation strings stay unchanged.
extension ProgressDayDisplay on ProgressDate {
  String get displayDay => _day(value);
}

/// Maps only the exact Vietnam IANA identifier to a friendly Vietnamese label.
/// Never guesses or invents localized labels for other timezone zones.
String progressTimezoneDisplay(String? timezone) {
  final raw = timezone?.trim();
  if (raw == null || raw.isEmpty) return '—';
  if (raw == 'Asia/Ho_Chi_Minh') return 'Giờ Việt Nam';
  return raw;
}

/// The private album orders ready photos by civil day, then ID. Pending
/// entries are separate and must never shift a visible photo's ordinal.
Map<ProgressPhoto, String> deletionAlbumLabels(List<ProgressPhoto> choices) {
  final groups = <(String, ProgressDate, bool), List<ProgressPhoto>>{};
  for (final row in choices) {
    final key = (row.ownerId, row.date, row.state == ProgressPhotoState.ready);
    (groups[key] ??= []).add(row);
  }
  final labels = <ProgressPhoto, String>{};
  for (final group in groups.values) {
    group.sort((a, b) => a.id.compareTo(b.id));
    for (final (i, row) in group.indexed) {
      final day = row.date.displayDay;
      final status = row.state == ProgressPhotoState.ready
          ? 'Ảnh'
          : 'Ảnh chưa sẵn sàng';
      labels[row] = group.length > 1
          ? '$day · $status ${i + 1}'
          : row.state == ProgressPhotoState.ready
          ? day
          : '$day · $status';
    }
  }
  return labels;
}

String _day(String iso) =>
    '${iso.substring(8)}/${iso.substring(5, 7)}/${iso.substring(0, 4)}';

// Only replace well-defined spans of the presentation contract. Preserve
// free-form phase names, even if the name itself includes a date or number.
final _phaseSuffix = RegExp(r' · (\d{4}-\d\d-\d\d) – (\d{4}-\d\d-\d\d)$');
final _metric = RegExp(
  r'^(\d{4}-\d\d-\d\d) · (\d+(?:\.\d+)? kg|Chưa có kg|Không ghi cân nặng) · '
  r'(\d+(?:\.\d+)? cm|Chưa có cm|Không ghi vòng eo)$',
);

String progressSummaryDisplay(String original) {
  final phase = _phaseSuffix.firstMatch(original);
  if (phase != null) {
    return '${original.substring(0, phase.start)} · '
        '${_day(phase[1]!)} – ${_day(phase[2]!)}';
  }
  final metric = _metric.firstMatch(original);
  if (metric == null) return original;
  final weight = metric[2]!
      .replaceAll('.', ',')
      .replaceFirst('Chưa có kg', 'Chưa có cân nặng');
  final waist = metric[3]!
      .replaceAll('.', ',')
      .replaceFirst('Chưa có cm', 'Chưa có số đo vòng eo');
  return '${_day(metric[1]!)} · $weight · $waist';
}
