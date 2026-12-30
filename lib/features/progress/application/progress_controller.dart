import 'dart:async';

import 'package:flutter/foundation.dart';

import '../domain/progress.dart';

/// Deliberately closed. This slice has no execute/save/upload/delete transport.
const progressWritesEnabled = false;

/// Opaque SDK-adapter scope, never a bearer token. Caller must rebind on every
/// account/session replacement and lock on signout. This is not backend auth.
final class ProgressSessionScope {
  ProgressSessionScope({required this.ownerId, required this.isCurrent}) {
    progressIdentifier(ownerId);
  }
  final String ownerId;
  final bool Function() isCurrent;
}

/// Supplied only after a future adapter has validated the server calendar.
/// Shape/lifetime checks here do not authenticate a server witness or IANA zone.
final class ProgressCalendar {
  ProgressCalendar({
    required this.scope,
    required this.today,
    required this.timezone,
    required this.preferenceVersion,
    required this.observedAtUtc,
    required this.expiresAtUtc,
  }) {
    progressTimezoneShape(timezone);
    if (preferenceVersion < 1 ||
        !observedAtUtc.isUtc ||
        !expiresAtUtc.isUtc ||
        !expiresAtUtc.isAfter(observedAtUtc) ||
        expiresAtUtc.difference(observedAtUtc) > const Duration(minutes: 5)) {
      throw const FormatException('Ngữ cảnh lịch không hợp lệ.');
    }
  }
  final ProgressSessionScope scope;
  final ProgressDate today;
  final String timezone;
  final int preferenceVersion;
  final DateTime observedAtUtc, expiresAtUtc;
}

final class ProgressReadResult {
  const ProgressReadResult({
    required this.scope,
    required this.snapshot,
    this.calendar,
  });
  final ProgressSessionScope scope;
  final ProgressSnapshot snapshot;
  final ProgressCalendar? calendar;
}

/// One complete consistent owner snapshot, ALL owner phases, and bounded
/// metrics/photo range. Real pagination/completeness validation belongs to the
/// future adapter; a fake is never a production/offline fallback.
abstract interface class ProgressReadGateway {
  Future<ProgressReadResult> read(
    ProgressSessionScope scope,
    ProgressRange range,
  );
}

enum ProgressViewPhase { locked, unavailable, loading, empty, ready, failed }

enum ProgressDraftPhase { none, invalid, preview, conflict }

enum ProgressLocalOperation {
  phaseCreate,
  phaseEdit,
  phaseDelete,
  metricCreate,
  metricPatch,
  metricDelete,
  metricRestore,
}

final class ProgressLocalPreview {
  ProgressLocalPreview({
    required this.operation,
    required this.snapshotRevision,
    required this.expectedVersion,
    required this.title,
    required this.summary,
    this.metric,
    this.goalPhase,
  }) {
    if ((metric == null) == (goalPhase == null)) {
      throw ArgumentError('Exactly one local target is required.');
    }
  }
  final ProgressLocalOperation operation;
  final String snapshotRevision, title, summary;
  final int expectedVersion;
  final ProgressDailyMetric? metric;
  final ProgressGoalPhase? goalPhase;
  List<String> get warningLabels => List.unmodifiable([
    if (metric?.warnings.contains(ProgressMetricKind.weight) ?? false)
      'Kiểm tra lại cân nặng đã nhập.',
    if (metric?.warnings.contains(ProgressMetricKind.waist) ?? false)
      'Kiểm tra lại vòng eo đã nhập.',
  ]);
}

final class ProgressViewState {
  ProgressViewState({
    required this.phase,
    required this.range,
    this.snapshot,
    this.comparison,
    List<ProgressPhoto> photoPair = const [],
    this.draftPhase = ProgressDraftPhase.none,
    this.preview,
    this.message,
    this.canPrepare = false,
    this.selectedPhaseId,
    this.selectedPhaseVersion,
  }) : photoPair = List.unmodifiable(photoPair);
  final ProgressViewPhase phase;
  final ProgressRange range;
  final ProgressSnapshot? snapshot;
  final ProgressComparison? comparison;
  final List<ProgressPhoto> photoPair;
  final ProgressDraftPhase draftPhase;
  final ProgressLocalPreview? preview;
  final String? message, selectedPhaseId;
  final int? selectedPhaseVersion;
  final bool canPrepare;
  bool get canCommit => false;
  String get writeGateLabel =>
      'Lưu tiến trình chưa được mở. Bản xem trước chưa được lưu.';
  String get photoLabel => photoPair.length == 2
      ? 'Đã chọn hai mốc ảnh; nguồn ảnh riêng tư chưa được kết nối.'
      : 'Chưa đủ hai ảnh khác ngày để so sánh.';
}

/// Read + deterministic local preparation ONLY. Caller owns lifecycle; widgets
/// observe state and issue intentions, never create IDs/parse/calculate/store.
final class ProgressController extends ChangeNotifier {
  ProgressController({
    required this.gateway,
    required this.initialRange,
    required this.idFactory,
    this.allowDraftPreparation = true,
    DateTime Function()? clock,
    this.timeout = const Duration(seconds: 15),
  }) : _clock = clock ?? _utcNow,
       _state = ProgressViewState(
         phase: ProgressViewPhase.locked,
         range: initialRange,
       ) {
    if (timeout <= Duration.zero) {
      throw ArgumentError('Positive timeout required.');
    }
  }
  static DateTime _utcNow() => DateTime.now().toUtc();
  final ProgressReadGateway? gateway;
  final ProgressRange initialRange;
  final String Function() idFactory;
  final bool allowDraftPreparation;
  final DateTime Function() _clock;
  final Duration timeout;
  ProgressSessionScope? _scope;
  // A verified deletion can arrive while an older read is still in flight.
  // Keep the signed read snapshot intact, including other in-progress drafts.
  final _removedPhotoIds = <String>{};
  final _hiddenPhotoIds = <String>{};

  bool photoTemporarilyHidden(ProgressPhoto photo) =>
      photo.state == ProgressPhotoState.deletePending ||
      _hiddenPhotoIds.contains(photo.id);

  // Hidden pending photos retain their slot until absence is verified.
  void quarantinePhotos(ProgressSessionScope scope, Set<String> ids) {
    if (ids.isEmpty || !_eligible || !identical(scope, _scope)) return;
    final previous = _hiddenPhotoIds.length;
    _hiddenPhotoIds.addAll(ids);
    if (_hiddenPhotoIds.length != previous) notifyListeners();
  }

  bool occupiesPhotoSlot(ProgressPhoto photo) =>
      photo.state != ProgressPhotoState.deleted &&
      !_removedPhotoIds.contains(photo.id);

  void noteVerifiedPhotoRemoval(ProgressSessionScope scope, String photoId) {
    if (!_eligible || !identical(scope, _scope)) return;
    if (_removedPhotoIds.add(photoId)) notifyListeners();
  }

  ProgressCalendar? _calendar;
  final _calendarAge = Stopwatch();
  Duration _calendarBudget = Duration.zero;
  Timer? _calendarTimer;
  ProgressViewState _state;
  int _epoch = 0;
  bool _disposed = false;
  bool get _eligible {
    try {
      return !_disposed && (_scope?.isCurrent() ?? false);
    } catch (_) {
      return false;
    }
  }

  /// Only a completed, current read without a calendar may bootstrap an
  /// account. An expired calendar, a failed read or a Review scope cannot.
  bool needsInitialTimezone(ProgressSessionScope scope) =>
      allowDraftPreparation &&
      _eligible &&
      identical(scope, _scope) &&
      _calendar == null &&
      _state.snapshot?.ownerId == scope.ownerId &&
      (_state.phase == ProgressViewPhase.empty ||
          _state.phase == ProgressViewPhase.ready);

  /// Exposes only an unexpired civil day for the active owner's local form.
  ProgressDate? get measurementToday =>
      _state.canPrepare && _calendarCurrent ? _calendar!.today : null;

  ProgressViewState get state {
    if (_disposed || (!_eligible && _scope != null)) {
      return ProgressViewState(
        phase: ProgressViewPhase.locked,
        range: _state.range,
      );
    }
    if (_state.canPrepare && !_calendarCurrent) {
      return ProgressViewState(
        phase: _state.phase,
        range: _state.range,
        snapshot: _state.snapshot,
        comparison: _state.comparison,
        photoPair: _state.photoPair,
        message: 'Cần tải lại lịch và múi giờ.',
        selectedPhaseId: _state.selectedPhaseId,
        selectedPhaseVersion: _state.selectedPhaseVersion,
      );
    }
    return _state;
  }

  bool _current(int epoch, ProgressSessionScope scope) =>
      !_disposed && epoch == _epoch && identical(_scope, scope) && _eligible;
  bool get _calendarCurrent {
    final calendar = _calendar;
    if (!_eligible || calendar == null || !identical(calendar.scope, _scope)) {
      return false;
    }
    final now = _clock().toUtc();
    return !now.isBefore(calendar.observedAtUtc) &&
        now.isBefore(calendar.expiresAtUtc) &&
        _calendarAge.elapsed < _calendarBudget;
  }

  void _emit(ProgressViewState next) {
    if (_disposed) return;
    _state = next;
    notifyListeners();
  }

  Future<void> bind(ProgressSessionScope? scope, {ProgressGoalPhase? phase}) {
    if (_disposed) return Future.value();
    _epoch++;
    if (!identical(scope, _scope)) {
      _removedPhotoIds.clear();
      _hiddenPhotoIds.clear();
    }
    _scope = scope;
    _calendar = null;
    _calendarTimer?.cancel();
    _calendarAge.stop();
    // A filter chosen by the previous session is private to that session.
    if (phase == null) return load(initialRange);
    // Review uses its own read-only controller. Never reset a Progress draft.
    if (phase.deleted || phase.ownerId != scope?.ownerId) {
      _emit(
        ProgressViewState(phase: ProgressViewPhase.locked, range: _state.range),
      );
      return Future.value();
    }
    return _loadPhase(phase).then<void>((_) {});
  }

  Future<void> reload() => load(_state.range);

  /// Re-read an applied command without carrying a stale phase version or
  /// inventing a successful selection. _loadPhase checks the fresh snapshot.
  Future<void> refreshApplied(ProgressLocalPreview applied) async {
    if (!_eligible || !identical(_state.preview, applied)) return;
    final phase = applied.goalPhase;
    if (phase != null && !phase.deleted) {
      await _loadPhase(phase);
      return;
    }
    if (phase?.deleted == true && phase?.id == _state.selectedPhaseId) {
      await load(initialRange);
      return;
    }
    final selected = _state.snapshot?.phases
        .where(
          (p) =>
              !p.deleted &&
              p.id == _state.selectedPhaseId &&
              p.version == _state.selectedPhaseVersion &&
              p.range.key == _state.range.key,
        )
        .firstOrNull;
    if (selected != null) {
      await _loadPhase(selected);
    } else {
      await reload();
    }
  }

  bool get hasRangeFilter => _state.range.key != initialRange.key;

  Future<void> resetRange() async {
    if (_disposed ||
        !_eligible ||
        (!hasRangeFilter && _state.selectedPhaseId == null) ||
        _state.preview != null ||
        _state.phase == ProgressViewPhase.loading) {
      return;
    }
    await load(initialRange);
  }

  /// Refresh a confirmed photo result without clearing a local metrics/phase
  /// draft, changing the range, or restoring a stale phase/session selection.
  Future<bool> refreshSavedPhotos() async {
    final before = _state, scope = _scope, reader = gateway, epoch = _epoch;
    if (!_readyToRead() ||
        scope == null ||
        reader == null ||
        before.preview != null ||
        before.draftPhase != ProgressDraftPhase.none) {
      return false;
    }
    try {
      final result = await reader.read(scope, before.range).timeout(timeout);
      if (!_current(epoch, scope) ||
          !identical(_state, before) ||
          !identical(result.scope, scope) ||
          result.snapshot.ownerId != scope.ownerId ||
          result.snapshot.range.key != before.range.key) {
        return false;
      }
      final snapshot = result.snapshot;
      final fresh = result.calendar;
      if ((fresh != null && !identical(fresh.scope, scope)) ||
          (_calendarCurrent &&
              (fresh == null ||
                  fresh.timezone != _calendar!.timezone ||
                  fresh.preferenceVersion != _calendar!.preferenceVersion ||
                  fresh.today != _calendar!.today))) {
        return false;
      }
      if (before.selectedPhaseId != null &&
          !snapshot.phases.any(
            (p) =>
                p.id == before.selectedPhaseId &&
                p.version == before.selectedPhaseVersion &&
                !p.deleted &&
                p.range.key == before.range.key,
          )) {
        return false;
      }
      final oldComparison = before.comparison;
      final comparison = oldComparison == null
          ? null
          : ProgressComparison.fromSnapshot(
              snapshot,
              oldComparison.start,
              oldComparison.end,
            );
      final pair = comparison == null || before.photoPair.length != 2
          ? const <ProgressPhoto>[]
          : progressPhotoPair(
              snapshot: snapshot,
              firstDate: comparison.start,
              secondDate: comparison.end,
              firstId: before.photoPair.first.id,
              secondId: before.photoPair.last.id,
            );
      _emit(
        ProgressViewState(
          phase: ProgressViewPhase.ready,
          range: before.range,
          snapshot: snapshot,
          comparison: comparison,
          photoPair: pair,
          canPrepare: _calendarCurrent,
          selectedPhaseId: before.selectedPhaseId,
          selectedPhaseVersion: before.selectedPhaseVersion,
        ),
      );
      return true;
    } catch (_) {
      // The photo receipt remains authoritative if refreshing the list fails.
      return false;
    }
  }

  Future<void> load(ProgressRange range) async {
    if (_disposed) return;
    final epoch = ++_epoch, scope = _scope;
    _calendar = null;
    _calendarTimer?.cancel();
    _calendarAge.stop();
    if (!_eligible || scope == null) {
      _emit(ProgressViewState(phase: ProgressViewPhase.locked, range: range));
      return;
    }
    final reader = gateway;
    if (reader == null) {
      _emit(
        ProgressViewState(
          phase: ProgressViewPhase.unavailable,
          range: range,
          message: 'Chưa kết nối nguồn tiến trình.',
        ),
      );
      return;
    }
    _emit(ProgressViewState(phase: ProgressViewPhase.loading, range: range));
    try {
      if (!_current(epoch, scope)) return;
      final result = await reader.read(scope, range).timeout(timeout);
      if (!_current(epoch, scope)) return;
      if (!identical(result.scope, scope) ||
          result.snapshot.ownerId != scope.ownerId ||
          result.snapshot.range.key != range.key ||
          (result.calendar != null &&
              !identical(result.calendar!.scope, scope))) {
        throw const FormatException('Snapshot binding mismatch.');
      }
      // A calendar authorizes draft preparation only. The read-only Review
      // controller validates its scope above but must not expire a saved read
      // when the draft timer would fire.
      _calendar = allowDraftPreparation ? result.calendar : null;
      final receivedAt = _clock().toUtc();
      final calendar = _calendar;
      _calendarBudget =
          calendar != null &&
              !receivedAt.isBefore(calendar.observedAtUtc) &&
              receivedAt.isBefore(calendar.expiresAtUtc)
          ? calendar.expiresAtUtc.difference(receivedAt)
          : Duration.zero;
      _calendarAge
        ..reset()
        ..start();
      if (_calendarCurrent) {
        _calendarTimer = Timer(_calendarBudget, () {
          if (_current(epoch, scope)) {
            // Never regain a spent calendar by moving the wall clock backward.
            _calendarBudget = Duration.zero;
            _local(
              draft: ProgressDraftPhase.invalid,
              message:
                  'Lịch đã hết hạn. Hãy tải lại trước khi chuẩn bị thay đổi.',
            );
          }
        });
      }
      final snapshot = result.snapshot;
      final empty =
          snapshot.metrics.every((m) => m.deleted) &&
          snapshot.phases.every((p) => p.deleted) &&
          snapshot.photos.every((p) => p.state == ProgressPhotoState.deleted);
      _emit(
        ProgressViewState(
          phase: empty ? ProgressViewPhase.empty : ProgressViewPhase.ready,
          range: range,
          snapshot: snapshot,
          canPrepare: _calendarCurrent,
        ),
      );
    } catch (_) {
      if (_current(epoch, scope)) {
        _calendar = null;
        _emit(
          ProgressViewState(
            phase: ProgressViewPhase.failed,
            range: range,
            message: 'Chưa tải được tiến trình. Hãy tải lại.',
          ),
        );
      }
    }
  }

  void _local({
    ProgressDraftPhase draft = ProgressDraftPhase.none,
    ProgressLocalPreview? preview,
    ProgressComparison? comparison,
    List<ProgressPhoto>? photoPair,
    String? message,
    bool clearComparison = false,
  }) {
    _emit(
      ProgressViewState(
        phase: _state.phase,
        range: _state.range,
        snapshot: _state.snapshot,
        comparison: clearComparison ? null : comparison ?? _state.comparison,
        photoPair: clearComparison ? const [] : photoPair ?? _state.photoPair,
        draftPhase: draft,
        preview: preview,
        message: message,
        canPrepare: _calendarCurrent,
        selectedPhaseId: _state.selectedPhaseId,
        selectedPhaseVersion: _state.selectedPhaseVersion,
      ),
    );
  }

  bool _readyToRead() =>
      _eligible &&
      _state.snapshot != null &&
      (_state.phase == ProgressViewPhase.ready ||
          _state.phase == ProgressViewPhase.empty);

  /// Local privacy invalidation only. Preserve metrics comparison, draft,
  /// warnings, selected phase and snapshot; do not read/reload or persist.
  void revokePhotoSelection(Set<String> photoIds) {
    if (_disposed || !_state.photoPair.any((p) => photoIds.contains(p.id))) {
      return;
    }
    final before = _state;
    _emit(
      ProgressViewState(
        phase: before.phase,
        range: before.range,
        snapshot: before.snapshot,
        comparison: before.comparison,
        draftPhase: before.draftPhase,
        preview: before.preview,
        message: before.message,
        canPrepare: before.canPrepare,
        selectedPhaseId: before.selectedPhaseId,
        selectedPhaseVersion: before.selectedPhaseVersion,
      ),
    );
  }

  bool _readyToPrepare() {
    if (!_readyToRead()) return false;
    if (!_calendarCurrent) {
      _local(
        draft: ProgressDraftPhase.invalid,
        message: 'Cần tải lại lịch và múi giờ trước khi chuẩn bị thay đổi.',
      );
      return false;
    }
    return true;
  }

  bool compareDates(
    ProgressDate a,
    ProgressDate b, {
    String? firstPhotoId,
    String? secondPhotoId,
  }) {
    if (!_readyToRead()) return false;
    try {
      final comparison = ProgressComparison.fromSnapshot(
        _state.snapshot!,
        a,
        b,
      );
      final pair = progressPhotoPair(
        snapshot: _state.snapshot!,
        firstDate: a,
        secondDate: b,
        firstId: firstPhotoId,
        secondId: secondPhotoId,
      );
      _local(comparison: comparison, photoPair: pair);
      return true;
    } on FormatException catch (e) {
      _local(
        draft: ProgressDraftPhase.invalid,
        message: e.message,
        clearComparison: true,
      );
      return false;
    }
  }

  Future<bool> selectPhase(String id, int expectedVersion) async {
    if (!_readyToRead()) return false;
    ProgressGoalPhase? chosen;
    for (final row in _state.snapshot!.phases) {
      if (row.id == id && !row.deleted && row.version == expectedVersion) {
        chosen = row;
      }
    }
    if (chosen == null) {
      _local(
        draft: ProgressDraftPhase.conflict,
        message: 'Giai đoạn đã thay đổi. Hãy tải lại.',
      );
      return false;
    }
    return _loadPhase(chosen);
  }

  Future<bool> _loadPhase(ProgressGoalPhase chosen) async {
    final epoch = _epoch;
    final scope = _scope!;
    final range = chosen.range,
        id = chosen.id,
        expectedVersion = chosen.version;
    await load(range);
    // load increments epoch once. A competing bind/load invalidates selection.
    if (!_current(epoch + 1, scope) || !_readyToRead()) return false;
    if (!_state.snapshot!.phases.any(
      (row) =>
          row.id == id &&
          !row.deleted &&
          row.version == expectedVersion &&
          row.range.key == range.key,
    )) {
      _local(
        draft: ProgressDraftPhase.conflict,
        message: 'Giai đoạn đổi trong lúc tải. Hãy chọn lại.',
      );
      return false;
    }
    _emit(
      ProgressViewState(
        phase: _state.phase,
        range: range,
        snapshot: _state.snapshot,
        canPrepare: _calendarCurrent,
        selectedPhaseId: id,
        selectedPhaseVersion: expectedVersion,
      ),
    );
    return true;
  }

  bool prepareMetric({
    required ProgressDate date,
    required ProgressMetricOperation operation,
    required int expectedVersion,
    ProgressFieldInput weight = const ProgressFieldInput.unchanged(),
    ProgressFieldInput waist = const ProgressFieldInput.unchanged(),
  }) {
    if (!_readyToPrepare()) return false;
    final scope = _scope!, snapshot = _state.snapshot!, calendar = _calendar!;
    final epoch = _epoch;
    try {
      if (!_state.range.contains(date)) {
        throw const FormatException('Chọn ngày trong khoảng đang xem.');
      }
      final old = snapshot.metricOn(date);
      final next = proposeProgressMetric(
        ownerId: scope.ownerId,
        createId: old?.id ?? idFactory(),
        date: date,
        timezone: calendar.timezone,
        today: calendar.today,
        expectedVersion: expectedVersion,
        operation: operation,
        current: old,
        weight: weight,
        waist: waist,
      );
      // An injected ID factory can trigger a synchronous session change.
      if (!_current(epoch, scope) ||
          !identical(snapshot, _state.snapshot) ||
          !_calendarCurrent) {
        return false;
      }
      final op = switch (operation) {
        ProgressMetricOperation.create => ProgressLocalOperation.metricCreate,
        ProgressMetricOperation.patch => ProgressLocalOperation.metricPatch,
        ProgressMetricOperation.delete => ProgressLocalOperation.metricDelete,
        ProgressMetricOperation.restore => ProgressLocalOperation.metricRestore,
      };
      _local(
        draft: ProgressDraftPhase.preview,
        preview: ProgressLocalPreview(
          operation: op,
          snapshotRevision: _state.snapshot!.revision,
          expectedVersion: expectedVersion,
          metric: next,
          title: next.deleted
              ? 'Xem trước xóa chỉ số ngày'
              : 'Xem trước chỉ số ngày',
          summary:
              '${date.value} · ${next.weight?.decimal ?? 'Chưa có'} kg · '
              '${next.waist?.decimal ?? 'Chưa có'} cm',
        ),
      );
      return true;
    } on ProgressConflict {
      if (!_current(epoch, scope)) return false;
      _local(
        draft: ProgressDraftPhase.conflict,
        message: 'Bản ghi đã thay đổi. Hãy tải lại.',
      );
    } on FormatException catch (e) {
      if (!_current(epoch, scope)) return false;
      _local(draft: ProgressDraftPhase.invalid, message: e.message);
    }
    return false;
  }

  bool preparePhase({
    String? id,
    required int expectedVersion,
    required ProgressRange range,
    required String name,
    required String objective,
    String note = '',
    bool delete = false,
  }) {
    if (!_readyToPrepare()) return false;
    final scope = _scope!, epoch = _epoch;
    try {
      final snapshot = _state.snapshot!;
      ProgressGoalPhase? previous;
      for (final row in snapshot.phases) {
        if (row.id == id) previous = row;
      }
      if ((id != null && (previous == null || previous.deleted)) ||
          expectedVersion != (previous?.version ?? 0) ||
          expectedVersion >= 2147483647 ||
          (delete && previous == null)) {
        throw const ProgressConflict();
      }
      final next = ProgressGoalPhase(
        id: previous?.id ?? idFactory(),
        ownerId: scope.ownerId,
        range: delete ? previous!.range : range,
        name: delete ? previous!.name : name.trim(),
        objective: delete ? previous!.objective : objective.trim(),
        note: delete ? previous!.note : note.trim(),
        version: expectedVersion + 1,
        deleted: delete,
      );
      if (progressPhaseConflicts(next, snapshot.phases)) {
        throw const FormatException(
          'Giai đoạn chồng ngày với giai đoạn hiện có.',
        );
      }
      if (!_current(epoch, scope) ||
          !_calendarCurrent ||
          !identical(snapshot, _state.snapshot)) {
        return false;
      }
      _local(
        draft: ProgressDraftPhase.preview,
        preview: ProgressLocalPreview(
          operation: delete
              ? ProgressLocalOperation.phaseDelete
              : previous == null
              ? ProgressLocalOperation.phaseCreate
              : ProgressLocalOperation.phaseEdit,
          snapshotRevision: snapshot.revision,
          expectedVersion: expectedVersion,
          goalPhase: next,
          title: delete ? 'Xem trước xóa giai đoạn' : 'Xem trước giai đoạn',
          summary:
              '${next.name} · ${next.range.start.value} – ${next.range.end.value}',
        ),
      );
      return true;
    } on ProgressConflict {
      if (!_current(epoch, scope)) return false;
      _local(
        draft: ProgressDraftPhase.conflict,
        message: 'Giai đoạn đã thay đổi. Hãy tải lại.',
      );
    } on FormatException catch (e) {
      if (!_current(epoch, scope)) return false;
      _local(draft: ProgressDraftPhase.invalid, message: e.message);
    }
    return false;
  }

  /// Presentation sends text intentions here; parsing stays out of widgets.
  bool compareDateText(String first, String second) {
    if (!_readyToRead()) return false;
    try {
      return compareDates(
        ProgressDate.parse(first),
        ProgressDate.parse(second),
      );
    } on FormatException catch (e) {
      _local(
        draft: ProgressDraftPhase.invalid,
        message: e.message,
        clearComparison: true,
      );
      return false;
    }
  }

  bool prepareMetricText({
    required String dateText,
    required ProgressMetricOperation operation,
    required int expectedVersion,
    ProgressFieldInput weight = const ProgressFieldInput.unchanged(),
    ProgressFieldInput waist = const ProgressFieldInput.unchanged(),
  }) {
    if (!_readyToPrepare()) return false;
    try {
      return prepareMetric(
        date: ProgressDate.parse(dateText),
        operation: operation,
        expectedVersion: expectedVersion,
        weight: weight,
        waist: waist,
      );
    } on FormatException catch (e) {
      _local(draft: ProgressDraftPhase.invalid, message: e.message);
      return false;
    }
  }

  bool preparePhaseText({
    String? id,
    required int expectedVersion,
    required String startDate,
    required String endDate,
    required String name,
    required String objective,
    String note = '',
    bool delete = false,
  }) {
    if (!_readyToPrepare()) return false;
    try {
      return preparePhase(
        id: id,
        expectedVersion: expectedVersion,
        range: ProgressRange(
          ProgressDate.parse(startDate),
          ProgressDate.parse(endDate),
        ),
        name: name,
        objective: objective,
        note: note,
        delete: delete,
      );
    } on FormatException catch (e) {
      _local(draft: ProgressDraftPhase.invalid, message: e.message);
      return false;
    }
  }

  void cancelPreview() {
    if (_readyToRead()) _local();
  }

  @override
  void dispose() {
    _disposed = true;
    _epoch++;
    _scope = null;
    _calendar = null;
    _calendarAge.stop();
    _calendarTimer?.cancel();
    _state = ProgressViewState(
      phase: ProgressViewPhase.locked,
      range: _state.range,
    );
    super.dispose();
  }
}
