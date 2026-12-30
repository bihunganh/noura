import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/noura_buttons.dart';
import '../../../../core/widgets/noura_inline_message.dart';
import '../../../../core/widgets/noura_surface.dart';
import '../../application/progress_controller.dart';
import '../../application/progress_draft_submission.dart';
import '../../application/progress_protocol.dart';
import '../../domain/progress.dart';
import 'progress_display.dart';
import '../../../history_hint.dart';

enum _SubmissionBusyKind { preparing, confirming, cancelling, reconciling }

final class _StatusBanner {
  const _StatusBanner({required this.message, required this.tone});

  final String message;
  final NouraMessageTone tone;
}

/// Standalone presentation section for server preview, explicit confirmation,
/// warning acknowledgement, and lookup-only pending recovery.
///
/// Parent owns [controller] and [submission] lifecycles. This widget never
/// disposes [controller] or [submission], never performs SDK/Auth/SQLite/network
/// operations directly, never inspects private preview proofs or parses targets,
/// and never bypasses `submission.isEnabled` or `controller.state.canCommit`.
class ProgressConfirmationSection extends StatefulWidget {
  const ProgressConfirmationSection({
    required this.controller,
    required this.submission,
    this.compact = false,
    this.showRecovery = true,
    super.key,
  });

  final ProgressController controller;
  final ProgressDraftSubmission submission;
  final bool compact;
  final bool showRecovery;

  static const rootKey = Key('progress-confirmation-section');
  static const writeGateKey = Key('progress-confirmation-write-gate');
  static const localUnsavedNoticeKey = Key(
    'progress-confirmation-local-unsaved',
  );
  static const stateNoticeKey = Key('progress-confirmation-state-notice');
  static const loadingKey = Key('progress-confirmation-loading');
  static const noDraftNoticeKey = Key('progress-confirmation-no-draft');

  static const prepareCardKey = Key('progress-confirmation-prepare-card');
  static const prepareButtonKey = Key('progress-confirmation-prepare');

  static const confirmationCardKey = Key('progress-confirmation-ticket-card');
  static const ticketTitleKey = Key('progress-confirmation-ticket-title');
  static const ticketSummaryKey = Key('progress-confirmation-ticket-summary');
  static const warningsSectionKey = Key('progress-confirmation-warnings');
  static const confirmButtonKey = Key('progress-confirmation-confirm');
  static const cancelTicketButtonKey = Key('progress-confirmation-cancel');

  static const recoverySectionKey = Key('progress-confirmation-recovery');
  static const reconcileButtonKey = Key('progress-confirmation-reconcile');
  static const statusMessageKey = Key('progress-confirmation-status');

  static Key warningToggleKey(String warningCode) =>
      ValueKey<String>('progress-confirmation-warning:$warningCode');

  @override
  ProgressConfirmationSectionState createState() =>
      ProgressConfirmationSectionState();
}

class ProgressConfirmationSectionState
    extends State<ProgressConfirmationSection> {
  ProgressSnapshot? _trackedSnapshot;
  ProgressLocalPreview? _trackedDraft;
  ProgressDraftPhase _trackedDraftPhase = ProgressDraftPhase.none;
  ProgressViewPhase? _trackedPhase;

  int _opToken = 0;
  int _instanceEpoch = 0;
  int _userActionEpoch = 0;
  int _formIntentEpoch = 0;
  int _sessionBoundaryEpoch = 0;
  int _reloadCycleCount = 0;
  _SubmissionBusyKind? _busyKind;

  PreparedProgressSubmission? _ticket;
  ProgressLocalPreview? _ticketDraft;
  final Set<String> _acknowledgedWarnings = <String>{};

  _StatusBanner? _statusBanner;
  bool _needsRecovery = false;
  bool _deferredSyncScheduled = false;

  bool get _isBusy => _busyKind != null;

  @override
  void initState() {
    super.initState();
    final initial = widget.controller.state;
    _trackedSnapshot = initial.snapshot;
    _trackedDraft = initial.preview;
    _trackedDraftPhase = initial.draftPhase;
    _trackedPhase = initial.phase;
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(covariant ProgressConfirmationSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    final controllerChanged = !identical(
      oldWidget.controller,
      widget.controller,
    );
    final submissionChanged = !identical(
      oldWidget.submission,
      widget.submission,
    );
    if (controllerChanged) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
    }
    if (controllerChanged || submissionChanged) {
      _instanceEpoch++;
      _resetAllPresentation(widget.controller.state);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _opToken++;
    _instanceEpoch++;
    _clearTicket();
    super.dispose();
  }

  void _clearTicket() {
    _ticket = null;
    _ticketDraft = null;
    _acknowledgedWarnings.clear();
  }

  void _invalidateActiveOp() {
    _opToken++;
    _busyKind = null;
  }

  void _resetAllPresentation(ProgressViewState state) {
    _invalidateActiveOp();
    _userActionEpoch++;
    _formIntentEpoch++;
    _sessionBoundaryEpoch++;
    _clearTicket();
    _statusBanner = null;
    _needsRecovery = false;
    _trackedSnapshot = state.snapshot;
    _trackedDraft = state.preview;
    _trackedDraftPhase = state.draftPhase;
    _trackedPhase = state.phase;
  }

  bool _isSessionBoundaryPhase(ProgressViewPhase phase) =>
      phase == ProgressViewPhase.locked ||
      phase == ProgressViewPhase.unavailable ||
      phase == ProgressViewPhase.loading ||
      phase == ProgressViewPhase.failed;

  bool _isHardSessionBoundaryPhase(ProgressViewPhase phase) =>
      phase == ProgressViewPhase.locked ||
      phase == ProgressViewPhase.unavailable ||
      phase == ProgressViewPhase.failed;

  bool _needsStateSync(ProgressViewState next) {
    if (!identical(_trackedSnapshot, next.snapshot)) return true;
    if (_isSessionBoundaryPhase(next.phase) &&
        (_trackedPhase != next.phase ||
            _isBusy ||
            _ticket != null ||
            _statusBanner != null ||
            _needsRecovery)) {
      return true;
    }
    if (!identical(_trackedDraft, next.preview) ||
        _trackedDraftPhase != next.draftPhase) {
      return true;
    }
    if (_ticket != null &&
        (!identical(_ticketDraft, next.preview) ||
            next.draftPhase != ProgressDraftPhase.preview ||
            !next.canPrepare)) {
      return true;
    }
    return false;
  }

  void _applyStateSync(ProgressViewState next) {
    final snapshotChanged = !identical(_trackedSnapshot, next.snapshot);
    final sessionBoundary = _isSessionBoundaryPhase(next.phase);
    final hardBoundary = _isHardSessionBoundaryPhase(next.phase);
    final draftChanged = !identical(_trackedDraft, next.preview);
    final draftPhaseChanged = _trackedDraftPhase != next.draftPhase;

    if (snapshotChanged || sessionBoundary) {
      // Session/snapshot transition or reload invalidates prior busy ownership
      // so a replacement session can act immediately without waiting for old
      // pending Futures, and an old finally cannot clear newer busy state.
      _invalidateActiveOp();
      _clearTicket();
      _statusBanner = null;
      _needsRecovery = false;
      if (next.phase == ProgressViewPhase.loading &&
          _trackedPhase != ProgressViewPhase.loading) {
        _reloadCycleCount++;
      }
      if (hardBoundary) {
        _sessionBoundaryEpoch++;
      }
      if (next.preview != null || next.draftPhase != ProgressDraftPhase.none) {
        _formIntentEpoch++;
      }
    } else if (draftChanged ||
        draftPhaseChanged ||
        (_ticket != null &&
            (!identical(_ticketDraft, next.preview) ||
                next.draftPhase != ProgressDraftPhase.preview ||
                !next.canPrepare))) {
      // Form/draft change invalidates any old confirmation ticket, clears
      // obsolete status banners from earlier operations, and clears pending
      // prepare/confirm busy ownership tied to the superseded draft.
      if (_busyKind == _SubmissionBusyKind.preparing ||
          _busyKind == _SubmissionBusyKind.confirming ||
          _busyKind == _SubmissionBusyKind.cancelling) {
        _invalidateActiveOp();
      }
      _formIntentEpoch++;
      _clearTicket();
      _statusBanner = null;
    }

    _trackedSnapshot = next.snapshot;
    _trackedDraft = next.preview;
    _trackedDraftPhase = next.draftPhase;
    _trackedPhase = next.phase;
  }

  void _onControllerChanged() {
    if (!mounted) return;
    final next = widget.controller.state;
    _applyStateSync(next);
    setState(() {});
  }

  void _scheduleDeferredSyncIfNeeded(ProgressViewState state) {
    if (!_needsStateSync(state)) return;
    if (_deferredSyncScheduled) return;
    _deferredSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _deferredSyncScheduled = false;
      if (!mounted) return;
      final current = widget.controller.state;
      if (_needsStateSync(current)) {
        setState(() => _applyStateSync(current));
      }
    });
  }

  bool _isCurrentTarget(
    ProgressController observedController,
    ProgressDraftSubmission observedSubmission,
    int startInstanceEpoch,
  ) =>
      mounted &&
      identical(widget.controller, observedController) &&
      identical(widget.submission, observedSubmission) &&
      _instanceEpoch == startInstanceEpoch;

  bool _isSameOp(
    ProgressController observedController,
    ProgressDraftSubmission observedSubmission,
    int startInstanceEpoch,
    int token,
  ) =>
      _isCurrentTarget(
        observedController,
        observedSubmission,
        startInstanceEpoch,
      ) &&
      _opToken == token;

  bool _canPublishAppliedSuccess({
    required ProgressController observedController,
    required ProgressDraftSubmission observedSubmission,
    required int startInstanceEpoch,
    required int startUserActionEpoch,
    required int startFormIntentEpoch,
    required int startSessionBoundaryEpoch,
    required int startReloadCycleCount,
    required ProgressSnapshot? startSnapshot,
  }) {
    if (!_isCurrentTarget(
      observedController,
      observedSubmission,
      startInstanceEpoch,
    )) {
      return false;
    }
    if (_isBusy || _ticket != null) return false;
    if (_userActionEpoch != startUserActionEpoch ||
        _formIntentEpoch != startFormIntentEpoch ||
        _sessionBoundaryEpoch != startSessionBoundaryEpoch ||
        _reloadCycleCount > startReloadCycleCount + 1) {
      return false;
    }
    final after = observedController.state;
    if (after.phase != ProgressViewPhase.ready &&
        after.phase != ProgressViewPhase.empty) {
      return false;
    }
    if (after.preview != null || after.draftPhase != ProgressDraftPhase.none) {
      return false;
    }
    final afterSnapshot = after.snapshot;
    if (afterSnapshot == null) return false;
    if (startSnapshot != null &&
        afterSnapshot.ownerId != startSnapshot.ownerId) {
      return false;
    }
    return true;
  }

  /// A Save tap authorizes only the exact manual draft on screen. Prepare
  /// verifies its canonical target, scope and expected version server-side.
  /// A warning or destructive change still needs a separate user decision.
  Future<void> saveManual(ProgressLocalPreview draft) async {
    final controller = widget.controller;
    final submission = widget.submission;
    final epoch = _instanceEpoch;
    final state = controller.state;
    final snapshot = state.snapshot;
    if (!widget.compact ||
        !submission.isEnabled ||
        !state.canPrepare ||
        !identical(state.preview, draft) ||
        snapshot == null ||
        _isBusy ||
        _ticket != null) {
      return;
    }
    final metric = draft.metric;
    final old = metric == null ? null : snapshot.metricOn(metric.date);
    if (draft.operation == ProgressLocalOperation.metricDelete ||
        draft.operation == ProgressLocalOperation.phaseDelete ||
        (old?.weight != null && metric?.weight == null) ||
        (old?.waist != null && metric?.waist == null)) {
      return;
    }

    await _handlePrepare(controller, submission, epoch, snapshot, draft);
    if (!_isCurrentTarget(controller, submission, epoch) ||
        !identical(controller.state.snapshot, snapshot) ||
        !identical(controller.state.preview, draft)) {
      return;
    }
    final ticket = _ticket;
    if (ticket == null) {
      _releaseManualFailure(controller, draft);
      return;
    }
    if (!identical(_ticketDraft, draft) ||
        ticket.warningCodes.isNotEmpty ||
        weightHint(metric, snapshot.metrics) != null) {
      return;
    }
    await _handleConfirmTicket(controller, submission, epoch, ticket, const []);
  }

  void _releaseManualFailure(
    ProgressController controller,
    ProgressLocalPreview draft,
  ) {
    if (!_needsRecovery || !identical(controller.state.preview, draft)) return;
    final banner = _statusBanner;
    // Release only the local preview. Preserve text, the journal and the
    // lookup action. No retry or preview renewal runs from this path.
    controller.cancelPreview();
    if (mounted && _needsRecovery) setState(() => _statusBanner = banner);
  }

  // The server preview is read-only. Keep its ticket tied to the exact row
  // that the user tapped and never show a second save workflow for deletion.
  Future<void> deleteMeasurement(ProgressDailyMetric row) async {
    final controller = widget.controller;
    final submission = widget.submission;
    final epoch = _instanceEpoch;
    final before = controller.state;
    final snapshot = before.snapshot;
    if (_isBusy ||
        !submission.isEnabled ||
        !before.canPrepare ||
        before.preview != null ||
        row.deleted ||
        snapshot == null ||
        !identical(snapshot.metricOn(row.date), row)) {
      return;
    }
    if (!controller.prepareMetric(
      date: row.date,
      operation: ProgressMetricOperation.delete,
      expectedVersion: row.version,
    )) {
      return;
    }
    final draft = controller.state.preview;
    if (draft == null ||
        draft.operation != ProgressLocalOperation.metricDelete ||
        draft.metric?.id != row.id ||
        draft.metric?.date != row.date) {
      return;
    }
    final values = [
      if (row.weight case final weight?)
        '${weight.decimal.replaceAll('.', ',')} kg',
      if (row.waist case final waist?)
        'Vòng eo ${waist.decimal.replaceAll('.', ',')} cm',
    ].join(' · ');
    await _confirmDeletion(
      controller,
      submission,
      epoch,
      snapshot,
      draft,
      title: 'Xóa số đo ngày ${row.date.displayDay}?',
      values: values,
      phase: false,
    );
  }

  Future<void> deletePhase(ProgressGoalPhase phase) async {
    final controller = widget.controller;
    final submission = widget.submission;
    final epoch = _instanceEpoch;
    final before = controller.state;
    final snapshot = before.snapshot;
    if (_isBusy ||
        !submission.isEnabled ||
        !before.canPrepare ||
        before.preview != null ||
        phase.deleted ||
        snapshot == null ||
        !snapshot.phases.any((p) => identical(p, phase))) {
      return;
    }
    if (!controller.preparePhase(
      id: phase.id,
      expectedVersion: phase.version,
      range: phase.range,
      name: phase.name,
      objective: phase.objective,
      note: phase.note,
      delete: true,
    )) {
      return;
    }
    final draft = controller.state.preview;
    if (draft == null ||
        draft.operation != ProgressLocalOperation.phaseDelete ||
        draft.goalPhase?.id != phase.id ||
        draft.expectedVersion != phase.version) {
      return;
    }
    await _confirmDeletion(
      controller,
      submission,
      epoch,
      snapshot,
      draft,
      title: 'Xóa giai đoạn?',
      values: draft.summary,
      phase: true,
    );
  }

  Future<void> _confirmDeletion(
    ProgressController controller,
    ProgressDraftSubmission submission,
    int epoch,
    ProgressSnapshot snapshot,
    ProgressLocalPreview draft, {
    required String title,
    required String values,
    required bool phase,
  }) async {
    bool current() =>
        _isCurrentTarget(controller, submission, epoch) &&
        identical(controller.state.snapshot, snapshot) &&
        identical(controller.state.preview, draft) &&
        controller.state.canPrepare;
    final waiting = _handlePrepare(
      controller,
      submission,
      epoch,
      snapshot,
      draft,
    );
    final accepted = await showDialog<PreparedProgressSubmission>(
      context: context,
      builder: (dialog) => ListenableBuilder(
        listenable: controller,
        builder: (_, _) => FutureBuilder<void>(
          future: waiting,
          builder: (_, task) {
            final valid = current();
            final loading =
                valid && task.connectionState != ConnectionState.done;
            final ticket = valid && !loading && identical(_ticketDraft, draft)
                ? _ticket
                : null;
            final ready = ticket != null && ticket.warningCodes.isEmpty;
            return AlertDialog(
              scrollable: true,
              title: Text(valid ? title : 'Dữ liệu đã thay đổi'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (valid) ...[
                    Text(values, style: Theme.of(dialog).textTheme.titleMedium),
                    const SizedBox(height: 12),
                  ],
                  if (loading)
                    const LinearProgressIndicator()
                  else if (ready)
                    Text(
                      phase
                          ? 'Các số đo đã ghi vẫn được giữ lại.'
                          : 'Bạn có thể nhập lại số đo cho ngày này. Các giá trị cũ sẽ bị xóa.',
                    )
                  else
                    Text(
                      valid
                          ? 'Chưa thể xóa. Hãy kiểm tra kết nối và yêu cầu đang chờ.'
                          : 'Hãy mở lại lịch sử để kiểm tra.',
                    ),
                ],
              ),
              actions: [
                TextButton(
                  key: phase
                      ? const Key('phase-delete-cancel')
                      : const Key('metric-delete-cancel'),
                  onPressed: () {
                    if (ModalRoute.of(dialog)?.isCurrent == true) {
                      Navigator.pop(dialog);
                    }
                  },
                  child: Text(ready || loading ? 'Hủy' : 'Đóng'),
                ),
                if (ready || loading)
                  FilledButton(
                    key: phase
                        ? const Key('phase-delete-confirm')
                        : const Key('metric-delete-confirm'),
                    style: FilledButton.styleFrom(
                      backgroundColor: Theme.of(dialog).colorScheme.error,
                      foregroundColor: Theme.of(dialog).colorScheme.onError,
                    ),
                    onPressed: !ready
                        ? null
                        : () {
                            if (current() &&
                                ModalRoute.of(dialog)?.isCurrent == true) {
                              Navigator.pop(dialog, ticket);
                            }
                          },
                    child: const Text('Xóa'),
                  ),
              ],
            );
          },
        ),
      ),
    );
    if (!current()) return;
    if (accepted == null || !identical(_ticket, accepted)) {
      controller.cancelPreview();
      return;
    }
    await _handleConfirmTicket(
      controller,
      submission,
      epoch,
      accepted,
      const [],
    );
    if (!_isCurrentTarget(controller, submission, epoch)) return;
    if (current()) {
      // A failed/uncertain request still belongs to the durable recovery
      // flow. Never turn it back into a generic save or silently retry it.
      final status = _statusBanner;
      controller.cancelPreview();
      if (mounted && _needsRecovery) {
        setState(() => _statusBanner = status);
        _feedback('Chưa xác nhận được kết quả xóa. Hãy kiểm tra trạng thái.');
      }
    }
  }

  void _feedback(String text) {
    if (ModalRoute.of(context)?.isCurrent != true) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _handlePrepare(
    ProgressController observedController,
    ProgressDraftSubmission observedSubmission,
    int startInstanceEpoch,
    ProgressSnapshot expectedSnapshot,
    ProgressLocalPreview expectedDraft,
  ) async {
    if (_isBusy || !observedSubmission.isEnabled) return;
    if (!_isCurrentTarget(
      observedController,
      observedSubmission,
      startInstanceEpoch,
    )) {
      return;
    }
    final current = observedController.state;
    if (!identical(current.snapshot, expectedSnapshot) ||
        !identical(current.preview, expectedDraft) ||
        current.draftPhase != ProgressDraftPhase.preview ||
        !current.canPrepare) {
      return;
    }

    final token = ++_opToken;
    _userActionEpoch++;
    setState(() {
      _busyKind = _SubmissionBusyKind.preparing;
      _clearTicket();
      _statusBanner = null;
    });

    try {
      final ticket = await observedSubmission.prepare();
      if (!_isSameOp(
        observedController,
        observedSubmission,
        startInstanceEpoch,
        token,
      )) {
        return;
      }
      final after = observedController.state;
      if (!identical(after.snapshot, expectedSnapshot) ||
          !identical(after.preview, expectedDraft) ||
          after.draftPhase != ProgressDraftPhase.preview ||
          !after.canPrepare) {
        return;
      }
      setState(() {
        _ticket = ticket;
        _ticketDraft = expectedDraft;
        _acknowledgedWarnings.clear();
        _needsRecovery = false;
        _statusBanner = null;
      });
    } catch (_) {
      if (!_isSameOp(
        observedController,
        observedSubmission,
        startInstanceEpoch,
        token,
      )) {
        return;
      }
      setState(() {
        _clearTicket();
        _needsRecovery = true;
        _statusBanner = widget.compact
            ? const _StatusBanner(
                message:
                    'Chưa thể lưu. Hãy kiểm tra kết nối hoặc kiểm tra trạng thái lần lưu trước.',
                tone: NouraMessageTone.error,
              )
            : const _StatusBanner(
                message:
                    'Chưa thể xem trước. Nếu đã gửi yêu cầu lưu, hãy chọn “Kiểm tra trạng thái”.',
                tone: NouraMessageTone.error,
              );
      });
    } finally {
      if (_isSameOp(
        observedController,
        observedSubmission,
        startInstanceEpoch,
        token,
      )) {
        setState(() => _busyKind = null);
      }
    }
  }

  Future<void> _handleCancelTicket(
    ProgressController observedController,
    ProgressDraftSubmission observedSubmission,
    int startInstanceEpoch,
    PreparedProgressSubmission ticket,
  ) async {
    if (_isBusy || !observedSubmission.isEnabled) return;
    if (!_isCurrentTarget(
          observedController,
          observedSubmission,
          startInstanceEpoch,
        ) ||
        !identical(_ticket, ticket)) {
      return;
    }

    final token = ++_opToken;
    _userActionEpoch++;
    setState(() {
      _busyKind = _SubmissionBusyKind.cancelling;
      _statusBanner = null;
    });

    try {
      await observedSubmission.confirm(
        ticket,
        userConfirmed: false,
        acknowledgedWarnings: const [],
      );
      if (!_isSameOp(
        observedController,
        observedSubmission,
        startInstanceEpoch,
        token,
      )) {
        return;
      }
      setState(() {
        _clearTicket();
        _statusBanner = const _StatusBanner(
          message: 'Đã hủy xác nhận. Thay đổi chưa được lưu.',
          tone: NouraMessageTone.information,
        );
      });
    } catch (_) {
      if (!_isSameOp(
        observedController,
        observedSubmission,
        startInstanceEpoch,
        token,
      )) {
        return;
      }
      setState(() {
        _clearTicket();
        _statusBanner = const _StatusBanner(
          message: 'Bản xem trước đã hết hạn. Hãy xem lại trước khi lưu.',
          tone: NouraMessageTone.warning,
        );
      });
    } finally {
      if (_isSameOp(
        observedController,
        observedSubmission,
        startInstanceEpoch,
        token,
      )) {
        setState(() {
          _clearTicket();
          _busyKind = null;
        });
        if (widget.compact) observedController.cancelPreview();
      }
    }
  }

  Future<void> _handleConfirmTicket(
    ProgressController observedController,
    ProgressDraftSubmission observedSubmission,
    int startInstanceEpoch,
    PreparedProgressSubmission ticket,
    List<String> acknowledgedWarnings,
  ) async {
    if (_isBusy || !observedSubmission.isEnabled) return;
    if (!_isCurrentTarget(
          observedController,
          observedSubmission,
          startInstanceEpoch,
        ) ||
        !identical(_ticket, ticket)) {
      return;
    }
    if (acknowledgedWarnings.length != ticket.warningCodes.length) return;
    final submittedDraft = _ticketDraft;
    final deleting =
        widget.compact &&
        _ticketDraft?.operation == ProgressLocalOperation.metricDelete;

    final token = ++_opToken;
    final startUserActionEpoch = ++_userActionEpoch;
    final startFormIntentEpoch = _formIntentEpoch;
    final startSessionBoundaryEpoch = _sessionBoundaryEpoch;
    final startReloadCycleCount = _reloadCycleCount;
    final startSnapshot = observedController.state.snapshot;
    setState(() {
      _busyKind = _SubmissionBusyKind.confirming;
      _statusBanner = null;
    });

    try {
      final result = await observedSubmission.confirm(
        ticket,
        userConfirmed: true,
        acknowledgedWarnings: acknowledgedWarnings,
        focusSavedPhase: widget.compact,
      );
      if (!_isCurrentTarget(
        observedController,
        observedSubmission,
        startInstanceEpoch,
      )) {
        return;
      }
      if (result == null) {
        // Stale session/form completion must never announce success.
        return;
      }
      if (result.outcome == ProgressOutcome.applied) {
        // confirm() calls controller.reload() before returning applied, which
        // advances _opToken via _onControllerChanged. Publish success only if
        // no newer form, ticket, user action, session boundary, or extra reload
        // intervened; never clear a newer ticket, warning selection, or busy op.
        if (_canPublishAppliedSuccess(
          observedController: observedController,
          observedSubmission: observedSubmission,
          startInstanceEpoch: startInstanceEpoch,
          startUserActionEpoch: startUserActionEpoch,
          startFormIntentEpoch: startFormIntentEpoch,
          startSessionBoundaryEpoch: startSessionBoundaryEpoch,
          startReloadCycleCount: startReloadCycleCount,
          startSnapshot: startSnapshot,
        )) {
          if (deleting) {
            _feedback('Đã xóa số đo.');
            return;
          }
          if (widget.compact) {
            _feedback(switch (submittedDraft?.operation) {
              ProgressLocalOperation.phaseCreate => 'Đã tạo giai đoạn.',
              ProgressLocalOperation.phaseEdit => 'Đã cập nhật giai đoạn.',
              ProgressLocalOperation.phaseDelete => 'Đã xóa giai đoạn.',
              _ => 'Đã lưu số đo.',
            });
            return;
          }
          setState(() {
            _needsRecovery = false;
            _statusBanner = const _StatusBanner(
              message: 'Đã lưu thay đổi tiến trình thành công.',
              tone: NouraMessageTone.success,
            );
          });
        }
        return;
      }
      if (!_isSameOp(
        observedController,
        observedSubmission,
        startInstanceEpoch,
        token,
      )) {
        return;
      }
      _clearTicket();
      _publishNonAppliedOutcome(result.outcome, fromRecovery: false);
    } catch (_) {
      if (!_isSameOp(
        observedController,
        observedSubmission,
        startInstanceEpoch,
        token,
      )) {
        return;
      }
      setState(() {
        _clearTicket();
        _needsRecovery = true;
        _statusBanner = const _StatusBanner(
          message:
              'Chưa rõ kết quả lưu. Yêu cầu vẫn được giữ. Hãy chọn “Kiểm tra trạng thái” và đừng gửi lại.',
          tone: NouraMessageTone.warning,
        );
      });
    } finally {
      if (_isSameOp(
        observedController,
        observedSubmission,
        startInstanceEpoch,
        token,
      )) {
        setState(() {
          _clearTicket();
          _busyKind = null;
        });
        if (widget.compact && !deleting && submittedDraft != null) {
          _releaseManualFailure(observedController, submittedDraft);
        }
      }
    }
  }

  Future<void> _handleReconcile(
    ProgressController observedController,
    ProgressDraftSubmission observedSubmission,
    int startInstanceEpoch,
  ) async {
    if (_isBusy || !observedSubmission.isEnabled) return;
    if (!_isCurrentTarget(
      observedController,
      observedSubmission,
      startInstanceEpoch,
    )) {
      return;
    }

    final token = ++_opToken;
    final startUserActionEpoch = ++_userActionEpoch;
    final startFormIntentEpoch = _formIntentEpoch;
    final startSessionBoundaryEpoch = _sessionBoundaryEpoch;
    final startReloadCycleCount = _reloadCycleCount;
    final startSnapshot = observedController.state.snapshot;
    setState(() {
      _busyKind = _SubmissionBusyKind.reconciling;
      _statusBanner = null;
    });

    try {
      final result = await observedSubmission.reconcile();
      if (!_isCurrentTarget(
        observedController,
        observedSubmission,
        startInstanceEpoch,
      )) {
        return;
      }
      if (result == null) {
        if (!_isSameOp(
          observedController,
          observedSubmission,
          startInstanceEpoch,
          token,
        )) {
          return;
        }
        setState(() {
          _needsRecovery = false;
          _statusBanner = const _StatusBanner(
            message: 'Không có yêu cầu lưu đang chờ.',
            tone: NouraMessageTone.information,
          );
        });
        return;
      }
      if (result.outcome == ProgressOutcome.applied) {
        if (_canPublishAppliedSuccess(
          observedController: observedController,
          observedSubmission: observedSubmission,
          startInstanceEpoch: startInstanceEpoch,
          startUserActionEpoch: startUserActionEpoch,
          startFormIntentEpoch: startFormIntentEpoch,
          startSessionBoundaryEpoch: startSessionBoundaryEpoch,
          startReloadCycleCount: startReloadCycleCount,
          startSnapshot: startSnapshot,
        )) {
          setState(() {
            _needsRecovery = false;
            _statusBanner = const _StatusBanner(
              message: 'Đã kiểm tra và xác nhận thay đổi đã được lưu.',
              tone: NouraMessageTone.success,
            );
          });
        }
        return;
      }
      if (!_isSameOp(
        observedController,
        observedSubmission,
        startInstanceEpoch,
        token,
      )) {
        return;
      }
      _publishNonAppliedOutcome(result.outcome, fromRecovery: true);
    } catch (_) {
      if (!_isSameOp(
        observedController,
        observedSubmission,
        startInstanceEpoch,
        token,
      )) {
        return;
      }
      setState(() {
        _needsRecovery = true;
        _statusBanner = const _StatusBanner(
          message:
              'Chưa thể kiểm tra. Yêu cầu lưu vẫn được giữ. Hãy thử lại sau.',
          tone: NouraMessageTone.error,
        );
      });
    } finally {
      if (_isSameOp(
        observedController,
        observedSubmission,
        startInstanceEpoch,
        token,
      )) {
        setState(() => _busyKind = null);
      }
    }
  }

  void _publishNonAppliedOutcome(
    ProgressOutcome outcome, {
    required bool fromRecovery,
  }) {
    setState(() {
      _needsRecovery = true;
      _statusBanner = switch (outcome) {
        ProgressOutcome.unknown => const _StatusBanner(
          message:
              'Chưa rõ thay đổi đã được lưu chưa. Chọn “Kiểm tra trạng thái” trước khi tiếp tục. Đừng gửi lại.',
          tone: NouraMessageTone.warning,
        ),
        ProgressOutcome.notFound => const _StatusBanner(
          message:
              'Chưa tìm thấy kết quả lưu. Hãy kiểm tra lại sau, đừng gửi lại hoặc xóa yêu cầu đang chờ.',
          tone: NouraMessageTone.warning,
        ),
        ProgressOutcome.rejected => _StatusBanner(
          message: fromRecovery
              ? 'Yêu cầu bị từ chối. Ứng dụng không tự gửi lại hoặc xóa yêu cầu.'
              : 'Yêu cầu lưu bị từ chối. Yêu cầu vẫn được giữ để kiểm tra và không tự gửi lại.',
          tone: NouraMessageTone.error,
        ),
        ProgressOutcome.applied => const _StatusBanner(
          message: 'Đã lưu thay đổi tiến trình thành công.',
          tone: NouraMessageTone.success,
        ),
      };
    });
  }

  void _toggleWarning(
    ProgressController observedController,
    ProgressDraftSubmission observedSubmission,
    int startInstanceEpoch,
    PreparedProgressSubmission ticket,
    String code,
  ) {
    if (_isBusy ||
        !_isCurrentTarget(
          observedController,
          observedSubmission,
          startInstanceEpoch,
        ) ||
        !identical(_ticket, ticket)) {
      return;
    }
    _userActionEpoch++;
    setState(() {
      if (!_acknowledgedWarnings.add(code)) {
        _acknowledgedWarnings.remove(code);
      }
    });
  }

  String _warningLabelFor(String code) => switch (code) {
    'weight_check' => 'Tôi đã kiểm tra lại cân nặng bất thường',
    'waist_check' => 'Tôi đã kiểm tra lại vòng eo bất thường',
    _ => 'Tôi đã kiểm tra cảnh báo $code',
  };

  @override
  Widget build(BuildContext context) {
    final observedController = widget.controller;
    final observedSubmission = widget.submission;
    final startInstanceEpoch = _instanceEpoch;
    final state = observedController.state;
    _scheduleDeferredSyncIfNeeded(state);

    final isEnabled = observedSubmission.isEnabled;
    final textTheme = Theme.of(context).textTheme;

    final deletingPhase =
        state.preview?.operation == ProgressLocalOperation.phaseDelete;
    if (widget.compact &&
        (deletingPhase ||
            state.preview?.operation == ProgressLocalOperation.metricDelete)) {
      return _busyKind == _SubmissionBusyKind.confirming
          ? LinearProgressIndicator(
              semanticsLabel: deletingPhase
                  ? 'Đang xóa giai đoạn'
                  : 'Đang xóa số đo',
            )
          : const SizedBox.shrink();
    }

    if (widget.compact && _isBusy && state.preview != null) {
      return const LinearProgressIndicator(
        semanticsLabel: 'Đang kiểm tra và lưu',
      );
    }
    if (widget.compact &&
        state.preview == null &&
        !_isBusy &&
        !_needsRecovery &&
        _statusBanner == null &&
        state.draftPhase != ProgressDraftPhase.none) {
      return const SizedBox.shrink();
    }
    if (widget.compact &&
        state.preview == null &&
        state.draftPhase == ProgressDraftPhase.none &&
        !_needsRecovery &&
        _statusBanner == null &&
        !_isBusy &&
        _ticket == null) {
      if (!isEnabled || state.snapshot == null) return const SizedBox.shrink();
      if (!widget.showRecovery) return const SizedBox.shrink();
      return TextButton.icon(
        key: ProgressConfirmationSection.reconcileButtonKey,
        onPressed: () => _handleReconcile(
          observedController,
          observedSubmission,
          startInstanceEpoch,
        ),
        icon: const Icon(Icons.manage_search_rounded),
        label: const Text('Kiểm tra lần lưu trước'),
      );
    }
    return KeyedSubtree(
      key: ProgressConfirmationSection.rootKey,
      child: NouraSurface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.compact && state.preview == null
                  ? 'Trạng thái lưu'
                  : 'Xác nhận lưu tiến trình',
              style: textTheme.titleMedium,
            ),
            const SizedBox(height: AppSpacing.sm),
            if (!isEnabled)
              _buildClosedGateBody(context, state)
            else
              _buildEnabledBody(
                context,
                observedController: observedController,
                observedSubmission: observedSubmission,
                startInstanceEpoch: startInstanceEpoch,
                state: state,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildClosedGateBody(BuildContext context, ProgressViewState state) {
    final hasLocalPreview =
        state.draftPhase == ProgressDraftPhase.preview && state.preview != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        NouraInlineMessage(
          key: ProgressConfirmationSection.writeGateKey,
          tone: NouraMessageTone.information,
          message: state.writeGateLabel,
        ),
        if (hasLocalPreview) ...[
          const SizedBox(height: AppSpacing.sm),
          NouraInlineMessage(
            key: ProgressConfirmationSection.localUnsavedNoticeKey,
            tone: NouraMessageTone.warning,
            message:
                '${state.preview!.title} chưa được lưu. Chưa thể xác nhận hoặc kiểm tra trạng thái lưu.',
          ),
        ],
      ],
    );
  }

  Widget _buildEnabledBody(
    BuildContext context, {
    required ProgressController observedController,
    required ProgressDraftSubmission observedSubmission,
    required int startInstanceEpoch,
    required ProgressViewState state,
  }) {
    final textTheme = Theme.of(context).textTheme;

    if (state.phase == ProgressViewPhase.locked) {
      return const NouraInlineMessage(
        key: ProgressConfirmationSection.stateNoticeKey,
        tone: NouraMessageTone.information,
        message: 'Đăng nhập để lưu tiến trình.',
      );
    }
    if (state.phase == ProgressViewPhase.unavailable) {
      return NouraInlineMessage(
        key: ProgressConfirmationSection.stateNoticeKey,
        tone: NouraMessageTone.information,
        message: state.message ?? 'Nguồn tiến trình chưa được kết nối.',
      );
    }
    if (state.phase == ProgressViewPhase.loading) {
      return const NouraInlineMessage(
        key: ProgressConfirmationSection.loadingKey,
        tone: NouraMessageTone.information,
        message: 'Đang tải tiến trình. Vui lòng chờ trước khi xác nhận.',
      );
    }
    if (state.phase == ProgressViewPhase.failed) {
      return NouraInlineMessage(
        key: ProgressConfirmationSection.stateNoticeKey,
        tone: NouraMessageTone.error,
        message: state.message ?? 'Chưa tải được tiến trình. Hãy tải lại.',
      );
    }

    final snapshot = state.snapshot;
    final draft = state.preview;
    final hasValidDraft =
        snapshot != null &&
        draft != null &&
        state.draftPhase == ProgressDraftPhase.preview &&
        state.canPrepare;

    final activeTicket =
        hasValidDraft &&
            _ticket != null &&
            identical(_ticketDraft, draft) &&
            identical(_trackedSnapshot, snapshot)
        ? _ticket
        : null;

    final rawStatusBanner = _statusBanner;
    final statusBanner =
        rawStatusBanner?.tone == NouraMessageTone.success &&
            (state.preview != null ||
                state.draftPhase != ProgressDraftPhase.none)
        ? null
        : rawStatusBanner;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (statusBanner != null) ...[
          NouraInlineMessage(
            key: ProgressConfirmationSection.statusMessageKey,
            tone: statusBanner.tone,
            message: statusBanner.message,
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        if (activeTicket != null)
          _buildTicketConfirmationCard(
            context,
            observedController: observedController,
            observedSubmission: observedSubmission,
            startInstanceEpoch: startInstanceEpoch,
            ticket: activeTicket,
          )
        else if (hasValidDraft)
          _buildPrepareCard(
            context,
            observedController: observedController,
            observedSubmission: observedSubmission,
            startInstanceEpoch: startInstanceEpoch,
            snapshot: snapshot,
            draft: draft,
          )
        else if (!widget.compact)
          NouraInlineMessage(
            key: ProgressConfirmationSection.noDraftNoticeKey,
            tone: NouraMessageTone.information,
            message: !state.canPrepare
                ? 'Tải lại ngày và múi giờ tài khoản để tiếp tục.'
                : 'Chọn “Xem trước” dưới biểu mẫu để kiểm tra thay đổi.',
          ),
        if (!widget.compact || _needsRecovery || !hasValidDraft)
          Container(
            margin: const EdgeInsets.only(top: AppSpacing.md),
            key: ProgressConfirmationSection.recoverySectionKey,
            padding: const EdgeInsets.all(AppSpacing.sm),
            decoration: BoxDecoration(
              color: _needsRecovery
                  ? AppColors.of(context).warning.withValues(alpha: 0.06)
                  : AppColors.of(context).surfaceElevated,
              borderRadius: BorderRadius.circular(AppRadii.control),
              border: Border.all(
                color: _needsRecovery
                    ? AppColors.of(context).warning
                    : AppColors.of(context).divider,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _needsRecovery
                      ? 'Chưa rõ kết quả lưu'
                      : 'Bạn đã gửi yêu cầu lưu?',
                  style: textTheme.labelLarge,
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  'Chỉ kiểm tra kết quả. Ứng dụng không gửi lại, tạo mới hay xóa yêu cầu đang chờ.',
                  style: textTheme.bodySmall,
                ),
                const SizedBox(height: AppSpacing.sm),
                NouraOutlinedButton(
                  key: ProgressConfirmationSection.reconcileButtonKey,
                  label: 'Kiểm tra trạng thái',
                  leadingIcon: Icons.manage_search_rounded,
                  isLoading: _busyKind == _SubmissionBusyKind.reconciling,
                  onPressed: _isBusy
                      ? null
                      : () => _handleReconcile(
                          observedController,
                          observedSubmission,
                          startInstanceEpoch,
                        ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildPrepareCard(
    BuildContext context, {
    required ProgressController observedController,
    required ProgressDraftSubmission observedSubmission,
    required int startInstanceEpoch,
    required ProgressSnapshot snapshot,
    required ProgressLocalPreview draft,
  }) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      key: ProgressConfirmationSection.prepareCardKey,
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.of(context).surfaceElevated,
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(color: AppColors.of(context).divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(draft.title, style: textTheme.titleSmall),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            progressSummaryDisplay(draft.summary),
            style: textTheme.bodyMedium,
          ),
          const SizedBox(height: AppSpacing.xs),
          const NouraInlineMessage(
            key: ProgressConfirmationSection.localUnsavedNoticeKey,
            tone: NouraMessageTone.information,
            message:
                'Thay đổi chưa được lưu. Kiểm tra lại rồi nhấn “Xác nhận lưu”.',
          ),
          const SizedBox(height: AppSpacing.sm),
          NouraPrimaryButton(
            key: ProgressConfirmationSection.prepareButtonKey,
            label: 'Kiểm tra trước khi lưu',
            leadingIcon: Icons.fact_check_outlined,
            isLoading: _busyKind == _SubmissionBusyKind.preparing,
            onPressed: _isBusy
                ? null
                : () => _handlePrepare(
                    observedController,
                    observedSubmission,
                    startInstanceEpoch,
                    snapshot,
                    draft,
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildTicketConfirmationCard(
    BuildContext context, {
    required ProgressController observedController,
    required ProgressDraftSubmission observedSubmission,
    required int startInstanceEpoch,
    required PreparedProgressSubmission ticket,
  }) {
    final textTheme = Theme.of(context).textTheme;
    final historyNote = weightHint(
      _ticketDraft?.metric,
      observedController.state.snapshot?.metrics ?? const [],
    );
    final warningCodes = ticket.warningCodes;
    final allWarningsAcked = warningCodes.every(_acknowledgedWarnings.contains);
    final orderedAckedWarnings = [
      for (final code in warningCodes)
        if (_acknowledgedWarnings.contains(code)) code,
    ];

    return Container(
      key: ProgressConfirmationSection.confirmationCardKey,
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.of(context).surfaceElevated,
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(color: AppColors.of(context).primary, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (historyNote != null)
            Text(historyNote, key: const Key('weight-history-note')),
          Text(
            ticket.title,
            key: ProgressConfirmationSection.ticketTitleKey,
            style: textTheme.titleMedium,
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            progressSummaryDisplay(ticket.summary),
            key: ProgressConfirmationSection.ticketSummaryKey,
            style: textTheme.bodyLarge,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Nhấn “Xác nhận lưu” để gửi thay đổi. Nếu chỉnh sửa, bạn cần xem trước lại.',
            style: textTheme.bodySmall,
          ),
          if (warningCodes.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Column(
              key: ProgressConfirmationSection.warningsSectionKey,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Kiểm tra từng cảnh báo trước khi lưu',
                  style: textTheme.labelLarge?.copyWith(
                    color: AppColors.of(context).warning,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                for (final (index, code) in warningCodes.indexed) ...[
                  if (index > 0) const SizedBox(height: AppSpacing.xs),
                  _WarningAckTile(
                    key: ProgressConfirmationSection.warningToggleKey(code),
                    label: _warningLabelFor(code),
                    checked: _acknowledgedWarnings.contains(code),
                    enabled: !_isBusy,
                    onToggle: () => _toggleWarning(
                      observedController,
                      observedSubmission,
                      startInstanceEpoch,
                      ticket,
                      code,
                    ),
                  ),
                ],
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          NouraPrimaryButton(
            key: ProgressConfirmationSection.confirmButtonKey,
            label: 'Xác nhận lưu',
            leadingIcon: Icons.check_circle_outline_rounded,
            isLoading: _busyKind == _SubmissionBusyKind.confirming,
            onPressed: !_isBusy && allWarningsAcked
                ? () => _handleConfirmTicket(
                    observedController,
                    observedSubmission,
                    startInstanceEpoch,
                    ticket,
                    orderedAckedWarnings,
                  )
                : null,
          ),
          const SizedBox(height: AppSpacing.xs),
          NouraOutlinedButton(
            key: ProgressConfirmationSection.cancelTicketButtonKey,
            label: 'Hủy xác nhận',
            leadingIcon: Icons.close_rounded,
            isLoading: _busyKind == _SubmissionBusyKind.cancelling,
            onPressed: _isBusy
                ? null
                : () => _handleCancelTicket(
                    observedController,
                    observedSubmission,
                    startInstanceEpoch,
                    ticket,
                  ),
          ),
        ],
      ),
    );
  }
}

class _WarningAckTile extends StatelessWidget {
  const _WarningAckTile({
    required this.label,
    required this.checked,
    required this.enabled,
    required this.onToggle,
    super.key,
  });

  final String label;
  final bool checked;
  final bool enabled;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final borderColor = !enabled
        ? AppColors.of(context).divider
        : checked
        ? AppColors.of(context).primary
        : AppColors.of(context).warning;
    final bgColor = !enabled
        ? AppColors.of(context).background
        : checked
        ? AppColors.of(context).surfaceSelected
        : AppColors.of(context).warning.withValues(alpha: 0.08);

    return Semantics(
      container: true,
      button: true,
      toggled: checked,
      enabled: enabled,
      label: label,
      onTap: enabled ? onToggle : null,
      excludeSemantics: true,
      child: Material(
        color: bgColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.control),
          side: BorderSide(color: borderColor),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onToggle : null,
          canRequestFocus: enabled,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppSizes.touchTarget,
              minWidth: AppSizes.touchTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xs,
              ),
              child: Row(
                children: [
                  Icon(
                    checked
                        ? Icons.check_box_rounded
                        : Icons.check_box_outline_blank_rounded,
                    color: !enabled
                        ? AppColors.of(context).textDisabled
                        : checked
                        ? AppColors.of(context).primary
                        : AppColors.of(context).warning,
                    size: AppSizes.iconMedium,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      label,
                      style: textTheme.bodyMedium?.copyWith(
                        color: !enabled
                            ? AppColors.of(context).textDisabled
                            : AppColors.of(context).textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
