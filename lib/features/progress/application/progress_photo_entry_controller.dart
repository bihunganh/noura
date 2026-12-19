import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/progress_native_photo_picker.dart';
import '../data/progress_photo_upload_runtime.dart';
import '../domain/progress.dart';
import 'progress_controller.dart';
import 'progress_photo_submission.dart';
import 'progress_runtime_policy.dart';

abstract interface class ProgressPhotoEntryUpload {
  String get backend;
  bool get isEnabled;
  Future<ProgressPhotoUploadResult> submit(
    ProgressSessionScope scope, {
    required ProgressDate date,
    required String timezone,
    required int preferenceVersion,
    required Uint8List original,
  });
  Future<ProgressPhotoUploadResult?> reconcile(ProgressSessionScope scope);
}

abstract interface class ProgressPhotoFirstUploadPort {
  Future<ProgressPhotoUploadResult> continueFirstUpload(
    ProgressPhotoReservation proof, {
    required Uint8List jpeg,
    required bool userConfirmed,
    required bool Function() isCurrent,
    required Future<ProgressCalendar?> Function() readCalendar,
  });
}

/// Thin port over the already-tested durable runtime. Caller owns its lifecycle.
final class SdkProgressPhotoEntryUpload
    implements ProgressPhotoEntryUpload, ProgressPhotoFirstUploadPort {
  SdkProgressPhotoEntryUpload({required this.runtime, required this.backend});
  final ProgressPhotoUploadRuntime runtime;
  @override
  final String backend;
  @override
  bool get isEnabled => runtime.isEnabled;
  @override
  Future<ProgressPhotoUploadResult> submit(
    ProgressSessionScope scope, {
    required ProgressDate date,
    required String timezone,
    required int preferenceVersion,
    required Uint8List original,
  }) => runtime.submitConfirmed(
    scope,
    userConfirmed: true,
    date: date,
    timezone: timezone,
    preferenceVersion: preferenceVersion,
    original: original,
  );
  @override
  Future<ProgressPhotoUploadResult> continueFirstUpload(
    ProgressPhotoReservation proof, {
    required Uint8List jpeg,
    required bool userConfirmed,
    required bool Function() isCurrent,
    required Future<ProgressCalendar?> Function() readCalendar,
  }) => runtime.continueFirstUpload(
    proof,
    jpeg: jpeg,
    userConfirmed: userConfirmed,
    isCurrent: isCurrent,
    readCalendar: readCalendar,
  );
  @override
  Future<ProgressPhotoUploadResult?> reconcile(ProgressSessionScope scope) =>
      runtime.reconcile(scope, userConfirmed: true);
}

enum ProgressPhotoEntryPhase {
  locked,
  idle,
  picking,
  preview,
  submitting,
  reconciling,
  pending,
  saved,
  failed,
}

/// Presentation API for a standalone UI. Snapshot is immutable; photo buffers
/// remain controller-owned and are revoked on form/session/reload/disposal.
final class ProgressPhotoEntryState {
  const ProgressPhotoEntryState({
    required this.phase,
    this.date,
    this.preview,
    this.timezone,
    this.message,
    this.firstUpload = false,
  });
  final ProgressPhotoEntryPhase phase;
  final bool firstUpload;
  final ProgressDate? date;
  final ProgressPickedPhoto? preview;
  final String? timezone, message;
  bool get isBusy => {
    ProgressPhotoEntryPhase.picking,
    ProgressPhotoEntryPhase.submitting,
    ProgressPhotoEntryPhase.reconciling,
  }.contains(phase);
}

final class ProgressPhotoEntryController extends ChangeNotifier {
  ProgressPhotoEntryController({
    this.policy = const ProgressRuntimePolicy.closed(),
    required this.progress,
    required this.picker,
    required this.upload,
    required this.currentScope,
    required this.calendarFor,
    DateTime Function()? clock,
  }) : _clock = clock ?? _utcNow,
       _testOnly = false {
    progress.addListener(refreshBinding);
    refreshBinding();
  }
  ProgressPhotoEntryController.forTesting({
    required this.progress,
    required this.picker,
    required ProgressPhotoEntryUpload this.upload,
    required this.currentScope,
    required this.calendarFor,
    DateTime Function()? clock,
  }) : policy = const ProgressRuntimePolicy.closed(),
       _clock = clock ?? _utcNow,
       _testOnly = true {
    final origin = Uri.parse(upload!.backend);
    if (origin.scheme != 'http' ||
        !{'127.0.0.1', '::1'}.contains(origin.host) ||
        origin.userInfo.isNotEmpty ||
        origin.path.isNotEmpty ||
        origin.hasQuery ||
        origin.hasFragment) {
      throw const ProgressPhotoSubmissionFailure();
    }
    progress.addListener(refreshBinding);
    refreshBinding();
  }
  final ProgressController progress;
  final ProgressPhotoPicker picker;
  final ProgressPhotoEntryUpload? upload;
  final ProgressSessionScope? Function() currentScope;
  final Future<ProgressCalendar?> Function(ProgressSessionScope) calendarFor;
  final DateTime Function() _clock;
  static DateTime _utcNow() => DateTime.now().toUtc();
  final ProgressRuntimePolicy policy;
  final bool _testOnly;
  ProgressPhotoEntryState _state = const ProgressPhotoEntryState(
    phase: ProgressPhotoEntryPhase.locked,
  );
  ProgressPhotoEntryState get state => _state;
  ProgressSessionScope? _boundScope;
  ProgressSnapshot? _snapshot;
  ProgressLocalPreview? _metricDraft;
  String? _selectedPhaseId;
  int? _selectedPhaseVersion;
  ProgressCalendar? _calendar;
  ProgressPickedPhoto? _selection;
  ProgressDate? _date;
  ProgressPhotoReservation? _reservation;
  final _calendarAge = Stopwatch();
  Timer? _calendarTimer;
  int _epoch = 0;
  bool _disposed = false;
  String get writeGateLabel => progress.state.writeGateLabel;
  bool get isEnabled =>
      !_disposed &&
      (policy.allowsWritesTo(upload?.backend ?? '') || _testOnly) &&
      picker.isEnabled &&
      (upload?.isEnabled ?? false);
  bool get _eligible {
    final scope = currentScope(), p = progress.state;
    return isEnabled &&
        scope != null &&
        policy.allowsMutationOwner(scope.ownerId) &&
        scope.isCurrent() &&
        p.snapshot?.ownerId == scope.ownerId &&
        {ProgressViewPhase.ready, ProgressViewPhase.empty}.contains(p.phase);
  }

  bool get canPick {
    if (!_eligible ||
        _state.isBusy ||
        (_state.phase == ProgressPhotoEntryPhase.pending &&
            _reservation == null)) {
      return false;
    }
    final scope = currentScope();
    return scope != null &&
        (!policy.privatePhotosOnly || !progress.needsInitialTimezone(scope));
  }

  bool get canConfirm =>
      _eligible &&
      _state.phase == ProgressPhotoEntryPhase.preview &&
      _selection != null &&
      !_selection!.isDisposed &&
      _fresh(_calendar);
  bool get canReconcile => _eligible && !_state.isBusy && _selection == null;

  void _emit(ProgressPhotoEntryPhase phase, {String? message}) {
    if (_disposed) return;
    _state = ProgressPhotoEntryState(
      phase: phase,
      date: _date,
      preview: _selection,
      firstUpload: _reservation != null,
      timezone: _calendar?.timezone,
      message: message,
    );
    notifyListeners();
  }

  void _clear() {
    ++_epoch;
    _reservation = null;
    picker.cancelPending();
    _selection?.dispose();
    _selection = null;
    _calendar = null;
    _calendarAge.stop();
    _calendarTimer?.cancel();
    _calendarTimer = null;
  }

  void refreshBinding() {
    if (_disposed) return;
    final scope = currentScope(), snapshot = progress.state.snapshot;
    final state = progress.state;
    if (!_eligible ||
        !identical(scope, _boundScope) ||
        !identical(snapshot, _snapshot) ||
        !identical(state.preview, _metricDraft) ||
        state.selectedPhaseId != _selectedPhaseId ||
        state.selectedPhaseVersion != _selectedPhaseVersion) {
      _clear();
      _date = null;
      _boundScope = scope;
      _snapshot = snapshot;
      _metricDraft = state.preview;
      _selectedPhaseId = state.selectedPhaseId;
      _selectedPhaseVersion = state.selectedPhaseVersion;
      _emit(
        _eligible
            ? ProgressPhotoEntryPhase.idle
            : ProgressPhotoEntryPhase.locked,
      );
    }
  }

  String? _dateProblem(
    ProgressDate date,
    ProgressCalendar calendar,
    ProgressSnapshot snapshot,
  ) {
    return date.compareTo(calendar.today) > 0
        ? 'Không thể ghi ảnh cho ngày tương lai.'
        : !snapshot.range.contains(date)
        ? 'Ngày chụp nằm ngoài khoảng đang xem. Hãy chọn lại khoảng ngày.'
        : snapshot.photos
                  .where((p) => p.date == date && progress.occupiesPhotoSlot(p))
                  .length >=
              3
        ? 'Ngày này đã có đủ 3 ảnh hoặc yêu cầu ảnh. Hãy kiểm tra album và các yêu cầu chờ.'
        : null;
  }

  bool setDate(ProgressDate date) {
    if (!_eligible ||
        _reservation != null ||
        (policy.privatePhotosOnly &&
            (_state.isBusy ||
                _state.phase == ProgressPhotoEntryPhase.pending))) {
      return false;
    }
    if (policy.privatePhotosOnly && canConfirm) {
      final problem = _dateProblem(date, _calendar!, progress.state.snapshot!);
      if (problem != null) {
        _emit(ProgressPhotoEntryPhase.preview, message: problem);
        return false;
      }
      _date = date;
      _emit(ProgressPhotoEntryPhase.preview);
      return true;
    }
    _clear();
    _date = date;
    _emit(ProgressPhotoEntryPhase.idle);
    return true;
  }

  bool _fresh(ProgressCalendar? value) {
    if (value == null ||
        !identical(value.scope, currentScope()) ||
        !value.scope.isCurrent()) {
      return false;
    }
    final now = _clock().toUtc();
    return !now.isBefore(value.observedAtUtc) &&
        now.isBefore(value.expiresAtUtc) &&
        _calendarAge.elapsed <
            value.expiresAtUtc.difference(value.observedAtUtc);
  }

  bool _current(
    int token,
    ProgressSessionScope scope,
    ProgressSnapshot snapshot,
  ) =>
      !_disposed &&
      token == _epoch &&
      _eligible &&
      identical(currentScope(), scope) &&
      identical(progress.state.snapshot, snapshot);
  void _acceptCalendar(ProgressCalendar value) {
    final now = _clock().toUtc();
    if (!identical(value.scope, currentScope()) ||
        now.isBefore(value.observedAtUtc) ||
        !now.isBefore(value.expiresAtUtc)) {
      throw const ProgressPhotoSubmissionFailure();
    }
    _calendar = value;
    _calendarAge.reset();
    _calendarAge.start();
    _calendarTimer?.cancel();
    final token = _epoch;
    _calendarTimer = Timer(value.expiresAtUtc.difference(now), () {
      if (!_disposed && token == _epoch) {
        _clear();
        _emit(
          ProgressPhotoEntryPhase.failed,
          message: 'Ngữ cảnh ngày đã hết hạn. Hãy chọn ảnh lại.',
        );
      }
    });
  }

  Future<void> pick() async {
    if (!canPick) return;
    final proof = _reservation;
    _clear();
    _reservation = proof;
    final token = _epoch,
        scope = currentScope()!,
        snapshot = progress.state.snapshot!;
    _emit(ProgressPhotoEntryPhase.picking);
    ProgressPickedPhoto? selected;
    try {
      final calendar = await calendarFor(scope);
      if (!_current(token, scope, snapshot)) return;
      if (calendar == null ||
          (proof != null &&
              (!identical(proof.scope, scope) ||
                  !proof.matchesCalendar(calendar) ||
                  proof.intent.date != _date))) {
        throw const ProgressPhotoSubmissionFailure();
      }
      _acceptCalendar(calendar);
      _date ??= calendar.today;
      // Reject impossible new SDK intents before choosing any private file.
      // A held reservation already owns its date and slot on the server.
      if (policy.privatePhotosOnly && proof == null) {
        final date = _date!;
        final problem = _dateProblem(date, calendar, snapshot);
        if (problem != null) {
          _clear();
          _emit(ProgressPhotoEntryPhase.failed, message: problem);
          return;
        }
      }
      selected = await picker.pick(scope);
      if (!_current(token, scope, snapshot) || !_fresh(_calendar)) return;
      if (selected == null) {
        _clear();
        _reservation = proof;
        _emit(
          proof == null
              ? ProgressPhotoEntryPhase.idle
              : ProgressPhotoEntryPhase.pending,
        );
        return;
      }
      if (proof != null && !proof.matches(selected.original)) {
        _clear();
        _reservation = proof;
        _emit(
          ProgressPhotoEntryPhase.pending,
          message:
              'Ảnh không khớp với lần giữ chỗ. Hãy chọn đúng ảnh gốc. Chưa tải ảnh lên.',
        );
        return;
      }
      _selection = selected;
      selected = null;
      _emit(
        ProgressPhotoEntryPhase.preview,
        message: proof == null
            ? null
            : 'Ảnh khớp với lần giữ chỗ. Chỉ tải lên sau khi bạn xác nhận.',
      );
    } catch (_) {
      if (_current(token, scope, snapshot)) {
        _clear();
        _emit(
          proof == null
              ? ProgressPhotoEntryPhase.failed
              : ProgressPhotoEntryPhase.pending,
          message: proof != null
              ? 'Chưa thể tiếp tục. Hãy kiểm tra lại kết quả lưu ảnh.'
              : 'Không thể chọn ảnh. Hãy chọn JPEG hoặc PNG hợp lệ và thử lại.',
        );
      }
    } finally {
      selected?.dispose();
    }
  }

  void cancelPreview() {
    if (_disposed) return;
    final proof = _reservation;
    _clear();
    if (proof != null && _eligible) {
      _emit(
        ProgressPhotoEntryPhase.pending,
        message:
            'Đã bỏ ảnh xem trước. Lần giữ chỗ vẫn còn. Hãy kiểm tra kết quả trước khi tiếp tục.',
      );
      return;
    }
    _emit(
      _eligible ? ProgressPhotoEntryPhase.idle : ProgressPhotoEntryPhase.locked,
    );
  }

  Future<void> confirm({required bool userConfirmed}) async {
    if (!userConfirmed || !canConfirm) return;
    final token = _epoch,
        scope = currentScope()!,
        snapshot = progress.state.snapshot!,
        calendar = _calendar!,
        photo = _selection!,
        date = _date!,
        proof = _reservation;
    _emit(ProgressPhotoEntryPhase.submitting);
    var handedToSdk = false;
    try {
      Future<ProgressCalendar?> readCalendar() async {
        final fresh = await calendarFor(scope);
        if (!_current(token, scope, snapshot) ||
            fresh == null ||
            (policy.privatePhotosOnly && date.compareTo(fresh.today) > 0) ||
            fresh.timezone != calendar.timezone ||
            fresh.preferenceVersion != calendar.preferenceVersion ||
            (proof != null &&
                (!identical(proof.scope, scope) ||
                    proof.intent.date != date ||
                    !proof.matchesCalendar(fresh)))) {
          throw const ProgressPhotoSubmissionFailure();
        }
        _acceptCalendar(fresh);
        _calendarTimer?.cancel();
        _calendarTimer = null;
        return fresh;
      }

      late final ProgressPhotoUploadResult result;
      if (proof != null) {
        handedToSdk = true;
        result = await (upload! as ProgressPhotoFirstUploadPort)
            .continueFirstUpload(
              proof,
              jpeg: photo.original,
              userConfirmed: userConfirmed,
              isCurrent: () =>
                  _current(token, scope, snapshot) &&
                  identical(_reservation, proof) &&
                  _fresh(_calendar),
              readCalendar: readCalendar,
            );
      } else {
        await readCalendar();
        if (!_current(token, scope, snapshot)) return;
        handedToSdk = true;
        result = await upload!.submit(
          scope,
          date: date,
          timezone: calendar.timezone,
          preferenceVersion: calendar.preferenceVersion,
          original: photo.original,
        );
      }
      if (!_current(token, scope, snapshot)) return;
      if (result.ownerId != scope.ownerId ||
          result.backend != upload!.backend) {
        throw const ProgressPhotoSubmissionFailure();
      }
      _clear();
      if (result.outcome == ProgressPhotoUploadOutcome.applied) {
        await _finishSaved(scope, 'Đã lưu ảnh riêng tư.');
        return;
      }
      _emit(
        result.cancelledByVerifiedDeletion
            ? ProgressPhotoEntryPhase.idle
            : ProgressPhotoEntryPhase.pending,
        message: result.cancelledByVerifiedDeletion
            ? 'Ảnh đã được xóa. Có thể chọn ảnh mới.'
            : 'Chưa xác định kết quả ảnh. Giữ nguyên yêu cầu để đối soát.',
      );
    } catch (_) {
      if (_current(token, scope, snapshot)) {
        _clear();
        _emit(
          handedToSdk
              ? ProgressPhotoEntryPhase.pending
              : ProgressPhotoEntryPhase.failed,
          message: handedToSdk
              ? 'Chưa xác định kết quả ảnh. Hãy đối soát, không gửi lại ảnh.'
              : 'Ngữ cảnh ngày đã thay đổi. Hãy chọn ảnh lại.',
        );
      }
    }
  }

  Future<void> reconcile({required bool userConfirmed}) async {
    if (!userConfirmed || !canReconcile) return;
    _clear();
    final token = _epoch,
        scope = currentScope()!,
        snapshot = progress.state.snapshot!;
    _emit(ProgressPhotoEntryPhase.reconciling);
    try {
      final result = await upload!.reconcile(scope);
      if (!_current(token, scope, snapshot)) return;
      if (result != null &&
          (result.ownerId != scope.ownerId ||
              result.backend != upload!.backend)) {
        throw const ProgressPhotoSubmissionFailure();
      }
      final proof = result?.reservation;
      if (proof != null &&
          (policy.privatePhotosOnly || _testOnly) &&
          upload is ProgressPhotoFirstUploadPort &&
          result!.outcome == ProgressPhotoUploadOutcome.unresolved &&
          identical(proof.scope, scope) &&
          proof.intent.ownerId == scope.ownerId &&
          proof.intent.backend == upload!.backend &&
          proof.intent.photoId == result.photoId) {
        _date = proof.intent.date;
        _reservation = proof;
        _emit(
          ProgressPhotoEntryPhase.pending,
          message:
              'Đã giữ chỗ cho ngày ${proof.intent.date.value} nhưng chưa gửi dữ liệu ảnh. Chọn lại đúng ảnh gốc để tải lần đầu.',
        );
        return;
      }
      if (result?.outcome == ProgressPhotoUploadOutcome.applied) {
        await _finishSaved(scope, 'Đã đối soát: ảnh đã được lưu.');
        return;
      }
      _emit(
        result == null
            ? ProgressPhotoEntryPhase.idle
            : result.cancelledByVerifiedDeletion
            ? ProgressPhotoEntryPhase.idle
            : ProgressPhotoEntryPhase.pending,
        message: result == null
            ? 'Không có yêu cầu ảnh chờ trên máy.'
            : result.cancelledByVerifiedDeletion
            ? 'Đã đối soát: ảnh đã được xóa. Có thể chọn ảnh mới.'
            : 'Yêu cầu ảnh vẫn chờ đối soát. Không gửi lại ảnh.',
      );
    } catch (_) {
      if (_current(token, scope, snapshot)) {
        _emit(
          ProgressPhotoEntryPhase.pending,
          message: 'Chưa thể đối soát ảnh. Yêu cầu chờ vẫn được giữ.',
        );
      }
    }
  }

  Future<void> _finishSaved(ProgressSessionScope scope, String message) async {
    final token = _epoch;
    final completedDate = _date;
    final refreshed = await progress.refreshSavedPhotos();
    // Our own snapshot replacement invalidates this binding exactly once.
    // Any additional edit/pick/session/range change owns the new form instead.
    if (_disposed ||
        !identical(currentScope(), scope) ||
        !scope.isCurrent() ||
        !_eligible ||
        _epoch != token + (refreshed ? 1 : 0)) {
      return;
    }
    _date = completedDate;
    _emit(
      ProgressPhotoEntryPhase.saved,
      message: refreshed
          ? message
          : '$message Nhấn Tải lại để cập nhật danh sách ảnh.',
    );
  }

  @override
  void dispose() {
    if (_disposed) return;
    _clear();
    _disposed = true;
    progress.removeListener(refreshBinding);
    super.dispose();
  }
}
