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

/// Thin port over the already-tested durable runtime. Caller owns its lifecycle.
final class SdkProgressPhotoEntryUpload implements ProgressPhotoEntryUpload {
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
  });
  final ProgressPhotoEntryPhase phase;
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
        scope.isCurrent() &&
        p.snapshot?.ownerId == scope.ownerId &&
        {ProgressViewPhase.ready, ProgressViewPhase.empty}.contains(p.phase);
  }

  bool get canPick =>
      _eligible &&
      !_state.isBusy &&
      _state.phase != ProgressPhotoEntryPhase.pending;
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
      timezone: _calendar?.timezone,
      message: message,
    );
    notifyListeners();
  }

  void _clear() {
    ++_epoch;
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

  bool setDate(ProgressDate date) {
    if (!_eligible) return false;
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
    _clear();
    final token = _epoch,
        scope = currentScope()!,
        snapshot = progress.state.snapshot!;
    _emit(ProgressPhotoEntryPhase.picking);
    ProgressPickedPhoto? selected;
    try {
      final calendar = await calendarFor(scope);
      if (!_current(token, scope, snapshot)) return;
      if (calendar == null) throw const ProgressPhotoSubmissionFailure();
      _acceptCalendar(calendar);
      _date ??= calendar.today;
      selected = await picker.pick(scope);
      if (!_current(token, scope, snapshot) || !_fresh(_calendar)) return;
      if (selected == null) {
        _emit(ProgressPhotoEntryPhase.idle);
        return;
      }
      _selection = selected;
      selected = null;
      _emit(ProgressPhotoEntryPhase.preview);
    } catch (_) {
      if (_current(token, scope, snapshot)) {
        _clear();
        _emit(
          ProgressPhotoEntryPhase.failed,
          message:
              'Không thể chọn ảnh. Hãy chọn JPEG hoặc PNG hợp lệ và thử lại.',
        );
      }
    } finally {
      selected?.dispose();
    }
  }

  void cancelPreview() {
    if (_disposed) return;
    _clear();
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
        date = _date!;
    _emit(ProgressPhotoEntryPhase.submitting);
    var handedToSdk = false;
    try {
      final fresh = await calendarFor(scope);
      if (!_current(token, scope, snapshot)) return;
      if (fresh == null ||
          fresh.timezone != calendar.timezone ||
          fresh.preferenceVersion != calendar.preferenceVersion) {
        throw const ProgressPhotoSubmissionFailure();
      }
      _acceptCalendar(fresh);
      // Preview freshness has served its purpose. Once handed to the SDK,
      // durable pending/result owns recovery; preview expiry cannot revoke it.
      _calendarTimer?.cancel();
      _calendarTimer = null;
      handedToSdk = true;
      final result = await upload!.submit(
        scope,
        date: date,
        timezone: calendar.timezone,
        preferenceVersion: calendar.preferenceVersion,
        original: photo.original,
      );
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
