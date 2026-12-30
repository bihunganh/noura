/// Local M3 implementation baseline. No backend/storage authorization implied.
const progressContractVersion = 'noura-progress-local-v1';

void progressIdentifier(String value) {
  if (value.isEmpty || value != value.trim() || value.length > 160) {
    throw const FormatException('Định danh tiến trình không hợp lệ.');
  }
}

void _version(int value) {
  if (value < 1 || value > 2147483647) {
    throw const FormatException('Phiên bản tiến trình không hợp lệ.');
  }
}

/// Shape check only. A future server adapter must validate IANA membership.
void progressTimezoneShape(String value) {
  if (value.length > 160 ||
      (value != 'UTC' &&
          !RegExp(r'^[A-Za-z_]+(/[A-Za-z0-9_+.-]+)+$').hasMatch(value)) ||
      value.startsWith('posix/') ||
      value.startsWith('right/')) {
    throw const FormatException('Tên múi giờ không hợp lệ.');
  }
}

final class ProgressDate implements Comparable<ProgressDate> {
  const ProgressDate._(this.value);

  factory ProgressDate.parse(String value) {
    final parsed = RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)
        ? DateTime.tryParse('${value}T00:00:00Z')
        : null;
    if (parsed == null ||
        parsed.year < 1900 ||
        parsed.year > 2100 ||
        parsed.toIso8601String().split('T').first != value) {
      throw const FormatException('Ngày phải hợp lệ trong khoảng 1900–2100.');
    }
    return ProgressDate._(value);
  }

  final String value;
  @override
  int compareTo(ProgressDate other) => value.compareTo(other.value);
  @override
  bool operator ==(Object other) =>
      other is ProgressDate && value == other.value;
  @override
  int get hashCode => value.hashCode;
  @override
  String toString() => value;
}

final class ProgressRange {
  ProgressRange(this.start, this.end) {
    if (start.compareTo(end) > 0) {
      throw const FormatException(
        'Ngày bắt đầu phải trước hoặc bằng ngày cuối.',
      );
    }
  }
  final ProgressDate start, end;
  bool contains(ProgressDate date) =>
      start.compareTo(date) <= 0 && date.compareTo(end) <= 0;
  bool overlaps(ProgressRange other) =>
      start.compareTo(other.end) <= 0 && other.start.compareTo(end) <= 0;
  String get key => '${start.value}/${end.value}';
}

enum ProgressMetricKind { weight, waist }

/// Strict canonical decimal grammar shared with the draft fixture oracle.
/// UI calls the controller parser; it must not round/parse values separately.
final class ProgressValue {
  const ProgressValue._(this.hundredths);
  factory ProgressValue.parse(String input) {
    if (!RegExp(r'^(0|[1-9]\d{0,3})(\.\d{1,2})?$').hasMatch(input)) {
      throw const FormatException(
        'Nhập số với dấu chấm, tối đa 2 số thập phân.',
      );
    }
    final parts = input.split('.');
    final units =
        int.parse(parts[0]) * 100 +
        (parts.length == 2 ? int.parse(parts[1].padRight(2, '0')) : 0);
    if (units <= 0 || units > 100000) {
      throw const FormatException('Giá trị phải lớn hơn 0 và tối đa 1000.00.');
    }
    return ProgressValue._(units);
  }
  final int hundredths;
  String get decimal => progressDecimal(hundredths);
  bool needsWarning(ProgressMetricKind kind) =>
      hundredths < 3000 ||
      hundredths > (kind == ProgressMetricKind.weight ? 35000 : 25000);
  @override
  bool operator ==(Object other) =>
      other is ProgressValue && hundredths == other.hundredths;
  @override
  int get hashCode => hundredths.hashCode;
}

String progressDecimal(int value, {bool signed = false}) {
  final magnitude = value.abs();
  final prefix = value < 0 ? '-' : (signed && value > 0 ? '+' : '');
  return '$prefix${magnitude ~/ 100}.${(magnitude % 100).toString().padLeft(2, '0')}';
}

final class ProgressGoalPhase {
  ProgressGoalPhase({
    required this.id,
    required this.ownerId,
    required this.range,
    required this.name,
    required this.objective,
    this.note = '',
    required this.version,
    this.deleted = false,
  }) {
    progressIdentifier(id);
    progressIdentifier(ownerId);
    _version(version);
    for (final field in [(name, 80), (objective, 500), (note, 1000)]) {
      if (field.$1 != field.$1.trim() || field.$1.runes.length > field.$2) {
        throw const FormatException(
          'Tên, mục tiêu hoặc ghi chú quá dài/sai dạng.',
        );
      }
    }
    if (name.isEmpty || objective.isEmpty) {
      throw const FormatException('Nhập tên và mục tiêu của giai đoạn.');
    }
  }
  final String id, ownerId, name, objective, note;
  final ProgressRange range;
  final int version;
  final bool deleted;
}

bool progressPhaseConflicts(
  ProgressGoalPhase candidate,
  Iterable<ProgressGoalPhase> existing,
) =>
    !candidate.deleted &&
    existing.any(
      (row) =>
          !row.deleted &&
          row.ownerId == candidate.ownerId &&
          row.id != candidate.id &&
          row.range.overlaps(candidate.range),
    );

final class ProgressDailyMetric {
  ProgressDailyMetric({
    required this.id,
    required this.ownerId,
    required this.date,
    required this.timezoneSnapshot,
    required this.version,
    this.weight,
    this.waist,
    this.deleted = false,
  }) {
    progressIdentifier(id);
    progressIdentifier(ownerId);
    progressTimezoneShape(timezoneSnapshot);
    _version(version);
    if ((!deleted && weight == null && waist == null) ||
        (deleted && (weight != null || waist != null))) {
      throw const FormatException('Bản ghi ngày cần ít nhất một chỉ số.');
    }
  }
  final String id, ownerId, timezoneSnapshot;
  final ProgressDate date;
  final int version;
  final ProgressValue? weight, waist;
  final bool deleted;
  List<ProgressMetricKind> get warnings => List.unmodifiable([
    if (weight?.needsWarning(ProgressMetricKind.weight) ?? false)
      ProgressMetricKind.weight,
    if (waist?.needsWarning(ProgressMetricKind.waist) ?? false)
      ProgressMetricKind.waist,
  ]);
}

enum ProgressFieldIntent { unchanged, set, clear }

final class ProgressFieldInput {
  const ProgressFieldInput.unchanged()
    : intent = ProgressFieldIntent.unchanged,
      text = null;
  const ProgressFieldInput.clear()
    : intent = ProgressFieldIntent.clear,
      text = null;
  const ProgressFieldInput.set(this.text) : intent = ProgressFieldIntent.set;
  final ProgressFieldIntent intent;
  final String? text;
  ProgressValue? resolve(ProgressValue? previous) => switch (intent) {
    ProgressFieldIntent.unchanged => previous,
    ProgressFieldIntent.clear => null,
    ProgressFieldIntent.set => ProgressValue.parse(text ?? ''),
  };
}

enum ProgressMetricOperation { create, patch, delete, restore }

final class ProgressConflict implements Exception {
  const ProgressConflict();
}

/// Computes a proposal only; never persists or authorizes it. Tombstones keep
/// owner/date/id. The backend must independently enforce UNIQUE + CAS + rights.
ProgressDailyMetric proposeProgressMetric({
  required String ownerId,
  required String createId,
  required ProgressDate date,
  required String timezone,
  required ProgressDate today,
  required int expectedVersion,
  required ProgressMetricOperation operation,
  ProgressDailyMetric? current,
  ProgressFieldInput weight = const ProgressFieldInput.unchanged(),
  ProgressFieldInput waist = const ProgressFieldInput.unchanged(),
}) {
  progressIdentifier(ownerId);
  if ((current != null &&
          (current.ownerId != ownerId || current.date != date)) ||
      expectedVersion != (current?.version ?? 0) ||
      expectedVersion >= 2147483647 ||
      (operation == ProgressMetricOperation.create && current != null) ||
      (operation == ProgressMetricOperation.restore &&
          !(current?.deleted ?? false)) ||
      ((operation == ProgressMetricOperation.patch ||
              operation == ProgressMetricOperation.delete) &&
          (current == null || current.deleted))) {
    throw const ProgressConflict();
  }
  if (operation != ProgressMetricOperation.delete &&
      date.compareTo(today) > 0) {
    throw const FormatException('Chưa thể ghi chỉ số cho ngày tương lai.');
  }
  final deleting = operation == ProgressMetricOperation.delete;
  return ProgressDailyMetric(
    id: current?.id ?? createId,
    ownerId: ownerId,
    date: date,
    timezoneSnapshot: current?.timezoneSnapshot ?? timezone,
    version: expectedVersion + 1,
    weight: deleting ? null : weight.resolve(current?.weight),
    waist: deleting ? null : waist.resolve(current?.waist),
    deleted: deleting,
  );
}

enum ProgressPhotoState {
  reserved,
  uploading,
  processing,
  ready,
  failed,
  deletePending,
  deleted,
}

/// Metadata only. Does not hold object keys, URLs, tokens or image bytes.
final class ProgressPhoto {
  ProgressPhoto({
    required this.id,
    required this.ownerId,
    required this.date,
    required this.version,
    required this.state,
  }) {
    progressIdentifier(id);
    progressIdentifier(ownerId);
    _version(version);
  }
  final String id, ownerId;
  final ProgressDate date;
  final int version;
  final ProgressPhotoState state;
}

final class ProgressSnapshot {
  ProgressSnapshot({
    required this.ownerId,
    required this.range,
    required this.revision,
    required List<ProgressGoalPhase> phases,
    required List<ProgressDailyMetric> metrics,
    required List<ProgressPhoto> photos,
  }) : phases = List.unmodifiable(phases),
       metrics = List.unmodifiable(metrics),
       photos = List.unmodifiable(photos) {
    progressIdentifier(ownerId);
    progressIdentifier(revision);
    final ids = <String>{};
    for (final row in this.phases) {
      if (row.ownerId != ownerId ||
          !ids.add('phase:${row.id}') ||
          progressPhaseConflicts(row, this.phases)) {
        throw const FormatException('Snapshot giai đoạn không nhất quán.');
      }
    }
    final days = <ProgressDate>{};
    for (final row in this.metrics) {
      if (row.ownerId != ownerId ||
          !ids.add('metric:${row.id}') ||
          !days.add(row.date) ||
          !range.contains(row.date)) {
        throw const FormatException('Snapshot chỉ số không nhất quán.');
      }
    }
    for (final row in this.photos) {
      if (row.ownerId != ownerId ||
          !ids.add('photo:${row.id}') ||
          !range.contains(row.date)) {
        throw const FormatException('Snapshot ảnh không nhất quán.');
      }
    }
  }
  final String ownerId, revision;
  final ProgressRange range;

  /// All phases for owner, including those outside the metrics/photo range,
  /// so local overlap validation cannot silently omit another phase.
  final List<ProgressGoalPhase> phases;
  final List<ProgressDailyMetric> metrics;
  final List<ProgressPhoto> photos;

  /// Only a photo refresh can replace a snapshot without an intervening
  /// loading/locked state. Never transfer edits to a newer row version.
  bool sameFormTargets(ProgressSnapshot previous) {
    if (ownerId != previous.ownerId ||
        range.key != previous.range.key ||
        phases.length != previous.phases.length ||
        metrics.length != previous.metrics.length) {
      return false;
    }
    final phaseKeys = {
      for (final p in previous.phases)
        (p.id, p.version, p.deleted, p.range.key),
    };
    final metricKeys = {
      for (final m in previous.metrics) (m.id, m.version, m.deleted, m.date),
    };
    return phases.every(
          (p) => phaseKeys.contains((p.id, p.version, p.deleted, p.range.key)),
        ) &&
        metrics.every(
          (m) => metricKeys.contains((m.id, m.version, m.deleted, m.date)),
        );
  }

  ProgressDailyMetric? metricOn(ProgressDate date) {
    for (final row in metrics) {
      if (row.date == date) return row;
    }
    return null;
  }
}

final class ProgressComparison {
  ProgressComparison._(this.start, this.end, this.startRecord, this.endRecord);
  factory ProgressComparison.fromSnapshot(
    ProgressSnapshot snapshot,
    ProgressDate a,
    ProgressDate b,
  ) {
    if (a == b || !snapshot.range.contains(a) || !snapshot.range.contains(b)) {
      throw const FormatException(
        'Chọn hai ngày khác nhau trong khoảng đang xem.',
      );
    }
    final start = a.compareTo(b) < 0 ? a : b;
    final end = a.compareTo(b) < 0 ? b : a;
    ProgressDailyMetric? live(ProgressDate d) {
      final row = snapshot.metricOn(d);
      return row?.deleted == false ? row : null;
    }

    return ProgressComparison._(start, end, live(start), live(end));
  }
  final ProgressDate start, end;
  final ProgressDailyMetric? startRecord, endRecord;
  int? get weightDelta =>
      startRecord?.weight == null || endRecord?.weight == null
      ? null
      : endRecord!.weight!.hundredths - startRecord!.weight!.hundredths;
  int? get waistDelta => startRecord?.waist == null || endRecord?.waist == null
      ? null
      : endRecord!.waist!.hundredths - startRecord!.waist!.hundredths;
  String get weightLabel => weightDelta == null
      ? 'Chưa đủ dữ liệu so sánh cân nặng'
      : '${progressDecimal(weightDelta!, signed: true)} kg';
  String get waistLabel => waistDelta == null
      ? 'Chưa đủ dữ liệu so sánh vòng eo'
      : '${progressDecimal(waistDelta!, signed: true)} cm';
}

/// Explicit IDs, same owner and distinct selected dates. No automatic nearest
/// photo selection and no metric inference from photographs.
List<ProgressPhoto> progressPhotoPair({
  required ProgressSnapshot snapshot,
  required ProgressDate firstDate,
  required ProgressDate secondDate,
  required String? firstId,
  required String? secondId,
}) {
  if (firstDate == secondDate ||
      !snapshot.range.contains(firstDate) ||
      !snapshot.range.contains(secondDate)) {
    return const [];
  }
  final selected = <ProgressPhoto>[];
  for (final choice in [(firstDate, firstId), (secondDate, secondId)]) {
    for (final row in snapshot.photos) {
      if (row.id == choice.$2 &&
          row.date == choice.$1 &&
          row.state == ProgressPhotoState.ready) {
        selected.add(row);
      }
    }
  }
  if (selected.length != 2) return const [];
  selected.sort((a, b) => a.date.compareTo(b.date));
  return List.unmodifiable(selected);
}
