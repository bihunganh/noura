import 'package:flutter/foundation.dart';
import '../../progress/application/progress_controller.dart';
import '../../progress/application/progress_review_projection.dart';
import '../data/module_review_source.dart';
import '../data/progress_review_capture.dart';
import '../data/review_progress_gateway.dart';
import '../domain/progress_review.dart';
import '../domain/nutrition_adherence.dart';
import 'review_controller.dart';
import 'review_session_phase_bridge.dart';

/// One authenticated generation of the protected Review route.
final class ReviewAppHost extends ChangeNotifier implements ReviewModulePorts {
  ReviewAppHost({
    required this.session,
    required this.day,
    required this.history,
    required this.gateway,
    required this.currentScope,
    required this.maxDays,
    Future<GoalHistory> Function(ReviewModuleLease)? goalReader,
  }) {
    controller = ReviewController(
      ModuleReviewSource(
        ports: this,
        maxNutritionDays: maxDays,
        goalReader: goalReader,
      ),
    );
    bridge = ReviewSessionPhaseBridge(controller)..bindSession(session);
  }

  final ReviewHostSession session;
  final int maxDays;
  final Future<ReviewNutritionDayLease> Function(ReviewModuleLease, String) day;
  final Future<ReviewWorkoutLease> Function(ReviewModuleLease) history;
  final ReviewProgressGateway? gateway;
  final ProgressSessionScope? Function() currentScope;
  late final ReviewController controller;
  late final ReviewSessionPhaseBridge bridge;
  ProgressController? _reader;
  Object _generation = Object();
  bool _revoked = false;
  bool loadingPhase = false;
  String? message;

  bool get current {
    try {
      return !_revoked && session.isCurrent();
    } catch (_) {
      return false;
    }
  }

  @override
  ReviewModuleLease capture(ReviewRequest request) => bridge.capture(request);
  @override
  Future<ReviewNutritionDayLease> nutritionDay(
    ReviewModuleLease lease,
    String date,
  ) => day(lease, date);
  @override
  Future<ReviewWorkoutLease> workoutHistory(ReviewModuleLease lease) =>
      history(lease);

  void _release() {
    _reader?.removeListener(_stateChanged);
    _reader?.dispose();
    _reader = null;
    gateway?.invalidate();
  }

  void _stateChanged() {
    // The bound read projection changed. Draft timers are disabled here.
    bridge.invalidate();
    message = 'Tiến trình đã thay đổi. Vui lòng chọn lại.';
    notifyListeners();
  }

  void revoke() {
    if (_revoked) return;
    _revoked = true;
    _generation = Object();
    _release();
    bridge.beginSessionChange();
    loadingPhase = false;
    message = null;
    notifyListeners();
  }

  Future<void> select(ReviewSelection selection) async {
    if (!current || selection.owner != session.ownerId) return;
    final ticket = bridge.beginPhaseChange();
    if (ticket == null) return;
    final generation = _generation = Object();
    _release();
    message = null;
    loadingPhase = selection.phase != null;
    notifyListeners();
    bool valid() => identical(_generation, generation) && current;
    if (!valid()) return;
    if (selection.phase != null) {
      // A stale phase must not label even a valid Nutrition or Workout range.
      try {
        await _prepare(selection);
      } catch (_) {
        if (!valid()) return;
        bridge.cancelPhaseChange(ticket);
        _release();
        loadingPhase = false;
        message =
            'Không xác nhận được giai đoạn. Quay lại Tiến trình để tải lại danh sách hoặc chọn khoảng ngày.';
        notifyListeners();
        return;
      }
      if (!valid()) return;
      loadingPhase = false;
      notifyListeners();
    }
    if (valid()) await bridge.completePhaseChange(ticket, selection);
  }

  Future<void> _prepare(ReviewSelection s) async {
    final scope = currentScope(), port = gateway;
    if (scope == null ||
        scope.ownerId != s.owner ||
        !scope.isCurrent() ||
        port == null) {
      throw StateError('Progress session unavailable.');
    }
    final reader = _reader = ProgressController(
      gateway: port,
      initialRange: s.range,
      allowDraftPreparation: false,
      idFactory: () => throw StateError('Review is read-only.'),
    );
    await reader.bind(scope, phase: s.phase);
    final state = reader.state;
    if (!identical(reader, _reader) ||
        !current ||
        !identical(scope, currentScope()) ||
        state.snapshot == null ||
        state.range.key != s.range.key ||
        state.selectedPhaseId != s.phase?.id ||
        state.selectedPhaseVersion != s.phase?.version ||
        port.producer.receiptFor(state.snapshot!, scope) == null) {
      throw StateError('Progress selection unavailable.');
    }
    if (s.firstDate != s.secondDate &&
        !reader.compareDates(
          s.firstDate,
          s.secondDate,
          firstPhotoId: s.firstPhotoId,
          secondPhotoId: s.secondPhotoId,
        )) {
      throw StateError('Progress comparison unavailable.');
    }
    reader.addListener(_stateChanged);
  }

  @override
  Future<ReviewProgressLease> progressProjection(
    ReviewModuleLease lease,
  ) async {
    final request = lease.request;
    lease.requireCurrent(request);
    if (request.selection.phase == null) await _prepare(request.selection);
    lease.requireCurrent(request);
    final reader = _reader!, scope = currentScope()!;
    final receipt = gateway!.producer.receiptFor(reader.state.snapshot!, scope);
    if (receipt == null) throw StateError('Missing Progress receipt.');
    return captureReviewProgressProjection<
      ProgressViewState,
      ProgressSessionScope
    >(
      lease: lease,
      currentState: () => reader.state,
      currentScope: currentScope,
      snapshotOf: (s) => s.snapshot,
      isReadableState: (s) =>
          s.phase == ProgressViewPhase.ready ||
          s.phase == ProgressViewPhase.empty,
      ownerOf: (s) => s.ownerId,
      scopeIsCurrent: (s) => s.isCurrent(),
      receipt: receipt,
      captureProjection: (state, scope) {
        final p = ProgressReviewProjection.capture(
          controller: reader,
          currentScope: currentScope,
        );
        return ReviewProgressProjectionBinding(
          state: state,
          scope: scope,
          read: p.read,
          isCurrent: () => p.isCurrent,
        );
      },
    );
  }

  @override
  void dispose() {
    _revoked = true;
    _generation = Object();
    _release();
    gateway?.dispose();
    bridge.dispose();
    controller.dispose();
    super.dispose();
  }
}
