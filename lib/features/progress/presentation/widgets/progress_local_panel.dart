import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/noura_buttons.dart';
import '../../../../core/widgets/noura_empty_state.dart';
import '../../../../core/widgets/noura_inline_message.dart';
import '../../../../core/widgets/noura_surface.dart';
import '../../application/progress_controller.dart';
import '../../domain/progress.dart';

/// Standalone local presentation panel for M3 Progress.
///
/// Caller owns [controller] lifecycle and initiates binding/reads. This panel
/// observes [controller], detaches cleanly on replacement or disposal, never
/// disposes [controller], never performs network/auth/DB/storage operations,
/// and never parses dates/numbers or computes domain deltas/warnings locally.
/// Persistence remains closed (`state.canCommit == false`).
class ProgressLocalPanel extends StatefulWidget {
  const ProgressLocalPanel({
    required this.controller,
    this.serverConfirmationAvailable = false,
    super.key,
  });

  final ProgressController controller;

  /// Copy-only flag for hosts that render a separate server-confirmation
  /// section below this panel. Never enables local writes or alters
  /// `state.canCommit`.
  final bool serverConfirmationAvailable;

  static const serverConfirmationAvailableCopy =
      'Bản xem trước cục bộ chưa lưu. Cần xác nhận máy chủ ở mục bên dưới để ghi.';

  static const lockedKey = Key('progress-local-locked');
  static const unavailableKey = Key('progress-local-unavailable');
  static const loadingKey = Key('progress-local-loading');
  static const errorKey = Key('progress-local-error');
  static const emptyKey = Key('progress-local-empty');
  static const contentKey = Key('progress-local-content');

  static const writeGateKey = Key('progress-local-write-gate');
  static const readOnlyNoticeKey = Key('progress-local-read-only-notice');
  static const controllerMessageKey = Key('progress-local-message');
  static const reloadButtonKey = Key('progress-local-reload');
  static const conflictReloadButtonKey = Key('progress-local-conflict-reload');

  static const previewSectionKey = Key('progress-local-preview');
  static const previewTitleKey = Key('progress-local-preview-title');
  static const previewSummaryKey = Key('progress-local-preview-summary');
  static const previewWarningsKey = Key('progress-local-preview-warnings');
  static const cancelPreviewButtonKey = Key('progress-local-cancel-preview');

  static const phaseSectionKey = Key('progress-local-phases');
  static const phaseCreateFormKey = Key('progress-local-phase-create-form');
  static const phaseCreateStartFieldKey = Key(
    'progress-local-phase-create-start',
  );
  static const phaseCreateEndFieldKey = Key('progress-local-phase-create-end');
  static const phaseCreateNameFieldKey = Key(
    'progress-local-phase-create-name',
  );
  static const phaseCreateObjectiveFieldKey = Key(
    'progress-local-phase-create-objective',
  );
  static const phaseCreateNoteFieldKey = Key(
    'progress-local-phase-create-note',
  );
  static const phaseCreateSubmitKey = Key('progress-local-phase-create-submit');

  static const phaseEditFormKey = Key('progress-local-phase-edit-form');
  static const phaseEditStartFieldKey = Key('progress-local-phase-edit-start');
  static const phaseEditEndFieldKey = Key('progress-local-phase-edit-end');
  static const phaseEditNameFieldKey = Key('progress-local-phase-edit-name');
  static const phaseEditObjectiveFieldKey = Key(
    'progress-local-phase-edit-objective',
  );
  static const phaseEditNoteFieldKey = Key('progress-local-phase-edit-note');
  static const phaseEditSubmitKey = Key('progress-local-phase-edit-submit');
  static const phaseEditCancelKey = Key('progress-local-phase-edit-cancel');

  static const metricSectionKey = Key('progress-local-metrics');
  static const tombstoneSectionKey = Key('progress-local-tombstones');
  static const metricCreateFormKey = Key('progress-local-metric-create-form');
  static const metricCreateDateFieldKey = Key(
    'progress-local-metric-create-date',
  );
  static const metricCreateWeightFieldKey = Key(
    'progress-local-metric-create-weight',
  );
  static const metricCreateWaistFieldKey = Key(
    'progress-local-metric-create-waist',
  );
  static const metricCreateSubmitKey = Key(
    'progress-local-metric-create-submit',
  );

  static const metricEditFormKey = Key('progress-local-metric-edit-form');
  static const metricEditWeightFieldKey = Key(
    'progress-local-metric-edit-weight',
  );
  static const metricEditWaistFieldKey = Key(
    'progress-local-metric-edit-waist',
  );
  static const metricEditClearWeightKey = Key(
    'progress-local-metric-edit-clear-weight',
  );
  static const metricEditClearWaistKey = Key(
    'progress-local-metric-edit-clear-waist',
  );
  static const metricEditSubmitKey = Key('progress-local-metric-edit-submit');
  static const metricEditCancelKey = Key('progress-local-metric-edit-cancel');

  static const metricRestoreFormKey = Key('progress-local-metric-restore-form');
  static const metricRestoreWeightFieldKey = Key(
    'progress-local-metric-restore-weight',
  );
  static const metricRestoreWaistFieldKey = Key(
    'progress-local-metric-restore-waist',
  );
  static const metricRestoreSubmitKey = Key(
    'progress-local-metric-restore-submit',
  );
  static const metricRestoreCancelKey = Key(
    'progress-local-metric-restore-cancel',
  );

  static const compareSectionKey = Key('progress-local-compare');
  static const compareFirstDateFieldKey = Key(
    'progress-local-compare-first-date',
  );
  static const compareSecondDateFieldKey = Key(
    'progress-local-compare-second-date',
  );
  static const compareButtonKey = Key('progress-local-compare-submit');
  static const comparisonResultKey = Key('progress-local-comparison-result');
  static const comparisonWeightLabelKey = Key(
    'progress-local-comparison-weight',
  );
  static const comparisonWaistLabelKey = Key('progress-local-comparison-waist');

  static const photoSectionKey = Key('progress-local-photos');
  static const photoLabelKey = Key('progress-local-photo-label');
  static const comparePhotosButtonKey = Key('progress-local-compare-photos');
  static const photoPairResultKey = Key('progress-local-photo-pair-result');

  static Key phaseRowKey(String id) =>
      ValueKey<String>('progress-phase-row:$id');
  static Key phaseSelectButtonKey(String id) =>
      ValueKey<String>('progress-phase-select:$id');
  static Key phaseEditButtonKey(String id) =>
      ValueKey<String>('progress-phase-edit:$id');
  static Key phaseDeleteButtonKey(String id) =>
      ValueKey<String>('progress-phase-delete:$id');

  static Key metricRowKey(String id) =>
      ValueKey<String>('progress-metric-row:$id');
  static Key metricEditButtonKey(String id) =>
      ValueKey<String>('progress-metric-edit:$id');
  static Key metricDeleteButtonKey(String id) =>
      ValueKey<String>('progress-metric-delete:$id');

  static Key tombstoneRowKey(String id) =>
      ValueKey<String>('progress-tombstone-row:$id');
  static Key tombstoneRestoreButtonKey(String id) =>
      ValueKey<String>('progress-tombstone-restore:$id');

  static Key photoRowKey(String id) =>
      ValueKey<String>('progress-photo-row:$id');
  static Key photoSelectFirstKey(String id) =>
      ValueKey<String>('progress-photo-select-first:$id');
  static Key photoSelectSecondKey(String id) =>
      ValueKey<String>('progress-photo-select-second:$id');

  @override
  State<ProgressLocalPanel> createState() => _ProgressLocalPanelState();
}

class _ProgressLocalPanelState extends State<ProgressLocalPanel> {
  final _compareFirstController = TextEditingController();
  final _compareSecondController = TextEditingController();

  final _createPhaseStartController = TextEditingController();
  final _createPhaseEndController = TextEditingController();
  final _createPhaseNameController = TextEditingController();
  final _createPhaseObjectiveController = TextEditingController();
  final _createPhaseNoteController = TextEditingController();

  final _editPhaseStartController = TextEditingController();
  final _editPhaseEndController = TextEditingController();
  final _editPhaseNameController = TextEditingController();
  final _editPhaseObjectiveController = TextEditingController();
  final _editPhaseNoteController = TextEditingController();

  final _createMetricDateController = TextEditingController();
  final _createMetricWeightController = TextEditingController();
  final _createMetricWaistController = TextEditingController();

  final _editMetricWeightController = TextEditingController();
  final _editMetricWaistController = TextEditingController();

  final _restoreMetricWeightController = TextEditingController();
  final _restoreMetricWaistController = TextEditingController();

  ProgressSnapshot? _trackedSnapshot;
  int _listenerTick = 0;
  int _asyncOpToken = 0;
  bool _isReloading = false;
  String? _selectingPhaseId;
  bool _startingUiAsyncOp = false;
  int _loadingEmitsDuringStart = 0;
  bool _deferredClearScheduled = false;

  ProgressGoalPhase? _editingPhase;
  ProgressDate? _editingMetricDate;
  bool _editClearWeight = false;
  bool _editClearWaist = false;
  ProgressDate? _restoringMetricDate;
  ProgressPhoto? _selectedFirstPhoto;
  ProgressPhoto? _selectedSecondPhoto;

  bool get _isBusy => _isReloading || _selectingPhaseId != null;

  void _invalidateActiveUiOp() {
    _asyncOpToken++;
    _isReloading = false;
    _selectingPhaseId = null;
  }

  @override
  void initState() {
    super.initState();
    _trackedSnapshot = widget.controller.state.snapshot;
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(covariant ProgressLocalPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller.removeListener(_onControllerChanged);
      _listenerTick++;
      _invalidateActiveUiOp();
      _startingUiAsyncOp = false;
      _loadingEmitsDuringStart = 0;
      _resetLocalFormState();
      _trackedSnapshot = widget.controller.state.snapshot;
      widget.controller.addListener(_onControllerChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _asyncOpToken++;
    _compareFirstController.dispose();
    _compareSecondController.dispose();
    _createPhaseStartController.dispose();
    _createPhaseEndController.dispose();
    _createPhaseNameController.dispose();
    _createPhaseObjectiveController.dispose();
    _createPhaseNoteController.dispose();
    _editPhaseStartController.dispose();
    _editPhaseEndController.dispose();
    _editPhaseNameController.dispose();
    _editPhaseObjectiveController.dispose();
    _editPhaseNoteController.dispose();
    _createMetricDateController.dispose();
    _createMetricWeightController.dispose();
    _createMetricWaistController.dispose();
    _editMetricWeightController.dispose();
    _editMetricWaistController.dispose();
    _restoreMetricWeightController.dispose();
    _restoreMetricWaistController.dispose();
    super.dispose();
  }

  bool _shouldClearForPhase(ProgressViewPhase phase) =>
      phase == ProgressViewPhase.locked ||
      phase == ProgressViewPhase.loading ||
      phase == ProgressViewPhase.unavailable;

  bool get _hasAnyLocalFormState =>
      _compareFirstController.text.isNotEmpty ||
      _compareSecondController.text.isNotEmpty ||
      _createPhaseStartController.text.isNotEmpty ||
      _createPhaseEndController.text.isNotEmpty ||
      _createPhaseNameController.text.isNotEmpty ||
      _createPhaseObjectiveController.text.isNotEmpty ||
      _createPhaseNoteController.text.isNotEmpty ||
      _editingPhase != null ||
      _editPhaseStartController.text.isNotEmpty ||
      _editPhaseEndController.text.isNotEmpty ||
      _editPhaseNameController.text.isNotEmpty ||
      _editPhaseObjectiveController.text.isNotEmpty ||
      _editPhaseNoteController.text.isNotEmpty ||
      _createMetricDateController.text.isNotEmpty ||
      _createMetricWeightController.text.isNotEmpty ||
      _createMetricWaistController.text.isNotEmpty ||
      _editingMetricDate != null ||
      _editMetricWeightController.text.isNotEmpty ||
      _editMetricWaistController.text.isNotEmpty ||
      _editClearWeight ||
      _editClearWaist ||
      _restoringMetricDate != null ||
      _restoreMetricWeightController.text.isNotEmpty ||
      _restoreMetricWaistController.text.isNotEmpty ||
      _selectedFirstPhoto != null ||
      _selectedSecondPhoto != null;

  bool _needsClear(ProgressViewState state) =>
      !identical(_trackedSnapshot, state.snapshot) ||
      (_shouldClearForPhase(state.phase) && _hasAnyLocalFormState);

  bool _needsDeferredSync(ProgressViewState state) =>
      _needsClear(state) ||
      (_isBusy && state.phase != ProgressViewPhase.loading);

  void _onControllerChanged() {
    if (!mounted) return;
    _listenerTick++;
    final nextState = widget.controller.state;
    if (_isBusy) {
      final ownsInitialLoadingEmit =
          _startingUiAsyncOp &&
          nextState.phase == ProgressViewPhase.loading &&
          _loadingEmitsDuringStart == 0;
      if (ownsInitialLoadingEmit) {
        _loadingEmitsDuringStart++;
      } else {
        _invalidateActiveUiOp();
      }
    }
    if (_needsClear(nextState)) {
      _resetLocalFormState();
      _trackedSnapshot = nextState.snapshot;
    }
    setState(() {});
  }

  void _scheduleDeferredClearIfNeeded(ProgressViewState state) {
    if (!_needsDeferredSync(state)) {
      return;
    }
    if (_deferredClearScheduled) return;
    _deferredClearScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _deferredClearScheduled = false;
      if (!mounted) return;
      final current = widget.controller.state;
      if (_needsDeferredSync(current)) {
        setState(() {
          if (_isBusy && current.phase != ProgressViewPhase.loading) {
            _invalidateActiveUiOp();
          }
          if (_needsClear(current)) {
            _resetLocalFormState();
            _trackedSnapshot = current.snapshot;
          }
        });
      }
    });
  }

  void _resetLocalFormState() {
    _compareFirstController.clear();
    _compareSecondController.clear();
    _createPhaseStartController.clear();
    _createPhaseEndController.clear();
    _createPhaseNameController.clear();
    _createPhaseObjectiveController.clear();
    _createPhaseNoteController.clear();
    _clearEditPhaseState();
    _createMetricDateController.clear();
    _createMetricWeightController.clear();
    _createMetricWaistController.clear();
    _clearEditMetricState();
    _clearRestoreMetricState();
    _selectedFirstPhoto = null;
    _selectedSecondPhoto = null;
  }

  void _clearEditPhaseState() {
    _editingPhase = null;
    _editPhaseStartController.clear();
    _editPhaseEndController.clear();
    _editPhaseNameController.clear();
    _editPhaseObjectiveController.clear();
    _editPhaseNoteController.clear();
  }

  void _clearEditMetricState() {
    _editingMetricDate = null;
    _editMetricWeightController.clear();
    _editMetricWaistController.clear();
    _editClearWeight = false;
    _editClearWaist = false;
  }

  void _clearRestoreMetricState() {
    _restoringMetricDate = null;
    _restoreMetricWeightController.clear();
    _restoreMetricWaistController.clear();
  }

  bool _isRendered(
    ProgressController observed,
    ProgressViewState rendered,
    int renderedTick,
  ) {
    if (!mounted ||
        !identical(widget.controller, observed) ||
        renderedTick != _listenerTick) {
      return false;
    }
    final current = observed.state;
    return current.phase == rendered.phase &&
        identical(current.snapshot, rendered.snapshot) &&
        current.range.key == rendered.range.key &&
        current.selectedPhaseId == rendered.selectedPhaseId &&
        current.selectedPhaseVersion == rendered.selectedPhaseVersion &&
        current.draftPhase == rendered.draftPhase &&
        identical(current.preview, rendered.preview);
  }

  Future<void> _handleReload(
    ProgressController observed,
    ProgressViewState rendered,
    int renderedTick,
  ) async {
    if (_isBusy || !_isRendered(observed, rendered, renderedTick)) return;
    final token = ++_asyncOpToken;
    setState(() => _isReloading = true);
    try {
      _startingUiAsyncOp = true;
      _loadingEmitsDuringStart = 0;
      final Future<void> op;
      try {
        op = observed.reload();
      } finally {
        _startingUiAsyncOp = false;
        _loadingEmitsDuringStart = 0;
      }
      await op;
    } finally {
      if (mounted &&
          identical(widget.controller, observed) &&
          _asyncOpToken == token) {
        setState(() => _isReloading = false);
      }
    }
  }

  Future<void> _handleSelectPhase(
    ProgressController observed,
    ProgressViewState rendered,
    int renderedTick,
    ProgressGoalPhase phase,
  ) async {
    if (_isBusy || !_isRendered(observed, rendered, renderedTick)) return;
    final token = ++_asyncOpToken;
    setState(() => _selectingPhaseId = phase.id);
    try {
      _startingUiAsyncOp = true;
      _loadingEmitsDuringStart = 0;
      final Future<bool> op;
      try {
        op = observed.selectPhase(phase.id, phase.version);
      } finally {
        _startingUiAsyncOp = false;
        _loadingEmitsDuringStart = 0;
      }
      await op;
    } finally {
      if (mounted &&
          identical(widget.controller, observed) &&
          _asyncOpToken == token) {
        setState(() => _selectingPhaseId = null);
      }
    }
  }

  void _handleCompareDateText(
    ProgressController observed,
    ProgressViewState rendered,
    int renderedTick,
  ) {
    if (_isBusy || !_isRendered(observed, rendered, renderedTick)) return;
    observed.compareDateText(
      _compareFirstController.text,
      _compareSecondController.text,
    );
  }

  void _handleComparePhotos(
    ProgressController observed,
    ProgressViewState rendered,
    int renderedTick,
  ) {
    if (_isBusy || !_isRendered(observed, rendered, renderedTick)) return;
    final first = _selectedFirstPhoto;
    final second = _selectedSecondPhoto;
    if (first == null || second == null) return;
    observed.compareDates(
      first.date,
      second.date,
      firstPhotoId: first.id,
      secondPhotoId: second.id,
    );
  }

  void _handleStartEditPhase(
    ProgressController observed,
    ProgressViewState rendered,
    int renderedTick,
    ProgressGoalPhase phase,
  ) {
    if (_isBusy ||
        !rendered.canPrepare ||
        !_isRendered(observed, rendered, renderedTick)) {
      return;
    }
    setState(() {
      _editingPhase = phase;
      _editPhaseStartController.text = phase.range.start.value;
      _editPhaseEndController.text = phase.range.end.value;
      _editPhaseNameController.text = phase.name;
      _editPhaseObjectiveController.text = phase.objective;
      _editPhaseNoteController.text = phase.note;
    });
  }

  void _handlePreparePhaseCreate(
    ProgressController observed,
    ProgressViewState rendered,
    int renderedTick,
  ) {
    if (_isBusy ||
        !rendered.canPrepare ||
        !_isRendered(observed, rendered, renderedTick)) {
      return;
    }
    observed.preparePhaseText(
      expectedVersion: 0,
      startDate: _createPhaseStartController.text,
      endDate: _createPhaseEndController.text,
      name: _createPhaseNameController.text,
      objective: _createPhaseObjectiveController.text,
      note: _createPhaseNoteController.text,
    );
  }

  void _handlePreparePhaseEdit(
    ProgressController observed,
    ProgressViewState rendered,
    int renderedTick,
    ProgressGoalPhase phase,
  ) {
    if (_isBusy ||
        !rendered.canPrepare ||
        !_isRendered(observed, rendered, renderedTick)) {
      return;
    }
    observed.preparePhaseText(
      id: phase.id,
      expectedVersion: phase.version,
      startDate: _editPhaseStartController.text,
      endDate: _editPhaseEndController.text,
      name: _editPhaseNameController.text,
      objective: _editPhaseObjectiveController.text,
      note: _editPhaseNoteController.text,
    );
  }

  void _handlePreparePhaseDelete(
    ProgressController observed,
    ProgressViewState rendered,
    int renderedTick,
    ProgressGoalPhase phase,
  ) {
    if (_isBusy ||
        !rendered.canPrepare ||
        !_isRendered(observed, rendered, renderedTick)) {
      return;
    }
    observed.preparePhaseText(
      id: phase.id,
      expectedVersion: phase.version,
      startDate: phase.range.start.value,
      endDate: phase.range.end.value,
      name: phase.name,
      objective: phase.objective,
      note: phase.note,
      delete: true,
    );
  }

  void _handleStartEditMetric(
    ProgressController observed,
    ProgressViewState rendered,
    int renderedTick,
    ProgressDailyMetric selectedRow,
  ) {
    if (_isBusy ||
        !rendered.canPrepare ||
        !_isRendered(observed, rendered, renderedTick)) {
      return;
    }
    final latest = rendered.snapshot?.metricOn(selectedRow.date);
    if (latest == null || latest.deleted) return;
    setState(() {
      _clearRestoreMetricState();
      _editingMetricDate = latest.date;
      _editMetricWeightController.clear();
      _editMetricWaistController.clear();
      _editClearWeight = false;
      _editClearWaist = false;
    });
  }

  void _handleStartRestoreMetric(
    ProgressController observed,
    ProgressViewState rendered,
    int renderedTick,
    ProgressDailyMetric selectedTombstone,
  ) {
    if (_isBusy ||
        !rendered.canPrepare ||
        !_isRendered(observed, rendered, renderedTick)) {
      return;
    }
    final latest = rendered.snapshot?.metricOn(selectedTombstone.date);
    if (latest == null || !latest.deleted) return;
    setState(() {
      _clearEditMetricState();
      _restoringMetricDate = latest.date;
      _restoreMetricWeightController.clear();
      _restoreMetricWaistController.clear();
    });
  }

  void _handlePrepareMetricCreate(
    ProgressController observed,
    ProgressViewState rendered,
    int renderedTick,
  ) {
    if (_isBusy ||
        !rendered.canPrepare ||
        !_isRendered(observed, rendered, renderedTick)) {
      return;
    }
    final weightText = _createMetricWeightController.text;
    final waistText = _createMetricWaistController.text;
    observed.prepareMetricText(
      dateText: _createMetricDateController.text,
      operation: ProgressMetricOperation.create,
      expectedVersion: 0,
      weight: weightText.isEmpty
          ? const ProgressFieldInput.unchanged()
          : ProgressFieldInput.set(weightText),
      waist: waistText.isEmpty
          ? const ProgressFieldInput.unchanged()
          : ProgressFieldInput.set(waistText),
    );
  }

  void _handlePrepareMetricEdit(
    ProgressController observed,
    ProgressViewState rendered,
    int renderedTick,
  ) {
    if (_isBusy ||
        !rendered.canPrepare ||
        !_isRendered(observed, rendered, renderedTick)) {
      return;
    }
    final selectedDate = _editingMetricDate;
    if (selectedDate == null) return;
    final currentRow = rendered.snapshot?.metricOn(selectedDate);
    if (currentRow == null || currentRow.deleted) return;
    final weightInput = _editClearWeight
        ? const ProgressFieldInput.clear()
        : _editMetricWeightController.text.isEmpty
        ? const ProgressFieldInput.unchanged()
        : ProgressFieldInput.set(_editMetricWeightController.text);
    final waistInput = _editClearWaist
        ? const ProgressFieldInput.clear()
        : _editMetricWaistController.text.isEmpty
        ? const ProgressFieldInput.unchanged()
        : ProgressFieldInput.set(_editMetricWaistController.text);
    observed.prepareMetricText(
      dateText: currentRow.date.value,
      operation: ProgressMetricOperation.patch,
      expectedVersion: currentRow.version,
      weight: weightInput,
      waist: waistInput,
    );
  }

  void _handlePrepareMetricDelete(
    ProgressController observed,
    ProgressViewState rendered,
    int renderedTick,
    ProgressDailyMetric selectedRow,
  ) {
    if (_isBusy ||
        !rendered.canPrepare ||
        !_isRendered(observed, rendered, renderedTick)) {
      return;
    }
    final currentRow = rendered.snapshot?.metricOn(selectedRow.date);
    if (currentRow == null || currentRow.deleted) return;
    observed.prepareMetricText(
      dateText: currentRow.date.value,
      operation: ProgressMetricOperation.delete,
      expectedVersion: currentRow.version,
    );
  }

  void _handlePrepareMetricRestore(
    ProgressController observed,
    ProgressViewState rendered,
    int renderedTick,
  ) {
    if (_isBusy ||
        !rendered.canPrepare ||
        !_isRendered(observed, rendered, renderedTick)) {
      return;
    }
    final selectedDate = _restoringMetricDate;
    if (selectedDate == null) return;
    final currentRow = rendered.snapshot?.metricOn(selectedDate);
    if (currentRow == null || !currentRow.deleted) return;
    final weightText = _restoreMetricWeightController.text;
    final waistText = _restoreMetricWaistController.text;
    observed.prepareMetricText(
      dateText: currentRow.date.value,
      operation: ProgressMetricOperation.restore,
      expectedVersion: currentRow.version,
      weight: weightText.isEmpty
          ? const ProgressFieldInput.unchanged()
          : ProgressFieldInput.set(weightText),
      waist: waistText.isEmpty
          ? const ProgressFieldInput.unchanged()
          : ProgressFieldInput.set(waistText),
    );
  }

  void _handleCancelPreview(
    ProgressController observed,
    ProgressViewState rendered,
    int renderedTick,
  ) {
    if (_isBusy || !_isRendered(observed, rendered, renderedTick)) return;
    observed.cancelPreview();
  }

  String _photoStateLabel(ProgressPhotoState state) => switch (state) {
    ProgressPhotoState.reserved => 'Đã giữ chỗ',
    ProgressPhotoState.uploading => 'Đang tải lên',
    ProgressPhotoState.processing => 'Đang xử lý',
    ProgressPhotoState.ready => 'Sẵn sàng',
    ProgressPhotoState.failed => 'Lỗi',
    ProgressPhotoState.deletePending => 'Chờ xóa',
    ProgressPhotoState.deleted => 'Đã xóa',
  };

  String _writeNoticeText(ProgressViewState state) =>
      widget.serverConfirmationAvailable
      ? ProgressLocalPanel.serverConfirmationAvailableCopy
      : state.writeGateLabel;

  String _previewNoticeText(ProgressViewState state) =>
      widget.serverConfirmationAvailable
      ? ProgressLocalPanel.serverConfirmationAvailableCopy
      : 'Chưa lưu (chỉ xem trước cục bộ). ${state.writeGateLabel}';

  @override
  Widget build(BuildContext context) {
    final observed = widget.controller;
    final state = observed.state;
    final renderedTick = _listenerTick;
    _scheduleDeferredClearIfNeeded(state);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return LayoutBuilder(
      builder: (context, constraints) {
        final content = Padding(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.md,
            AppSpacing.md,
            AppSpacing.md + bottomInset,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              NouraInlineMessage(
                key: ProgressLocalPanel.writeGateKey,
                tone: NouraMessageTone.information,
                message: _writeNoticeText(state),
              ),
              const SizedBox(height: AppSpacing.md),
              _buildPhaseBody(context, observed, state, renderedTick),
            ],
          ),
        );
        if (constraints.hasBoundedHeight) {
          return SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: content,
          );
        }
        return content;
      },
    );
  }

  Widget _buildPhaseBody(
    BuildContext context,
    ProgressController observed,
    ProgressViewState state,
    int renderedTick,
  ) {
    return switch (state.phase) {
      ProgressViewPhase.locked => const NouraEmptyState(
        key: ProgressLocalPanel.lockedKey,
        icon: Icons.lock_outline_rounded,
        title: 'Tiến trình đang khóa',
        message:
            'Cần đăng nhập tài khoản hợp lệ để xem lịch sử và chuẩn bị '
            'thay đổi tiến trình.',
      ),
      ProgressViewPhase.unavailable => NouraEmptyState(
        key: ProgressLocalPanel.unavailableKey,
        icon: Icons.link_off_rounded,
        tone: NouraFeedbackTone.information,
        title: 'Nguồn tiến trình chưa sẵn sàng',
        message: state.message ?? 'Chưa kết nối nguồn tiến trình.',
      ),
      ProgressViewPhase.loading => const NouraEmptyState(
        key: ProgressLocalPanel.loadingKey,
        icon: Icons.hourglass_top_rounded,
        isLoading: true,
        title: 'Đang tải tiến trình',
        message: 'Đang đọc dữ liệu tiến trình cho phiên hiện tại.',
      ),
      ProgressViewPhase.failed => Semantics(
        liveRegion: true,
        child: NouraEmptyState(
          key: ProgressLocalPanel.errorKey,
          icon: Icons.cloud_off_rounded,
          tone: NouraFeedbackTone.error,
          title: 'Chưa tải được tiến trình',
          message: state.message ?? 'Chưa tải được tiến trình. Hãy tải lại.',
          action: NouraOutlinedButton(
            key: ProgressLocalPanel.reloadButtonKey,
            label: 'Tải lại',
            leadingIcon: Icons.refresh_rounded,
            isLoading: _isReloading,
            onPressed: _isBusy
                ? null
                : () => _handleReload(observed, state, renderedTick),
          ),
        ),
      ),
      ProgressViewPhase.empty || ProgressViewPhase.ready => _buildSnapshotView(
        context,
        observed,
        state,
        renderedTick,
      ),
    };
  }

  Widget _buildSnapshotView(
    BuildContext context,
    ProgressController observed,
    ProgressViewState state,
    int renderedTick,
  ) {
    final snapshot = state.snapshot;
    if (snapshot == null) {
      return const NouraEmptyState(
        key: ProgressLocalPanel.lockedKey,
        icon: Icons.lock_outline_rounded,
        title: 'Tiến trình đang khóa',
        message:
            'Cần đăng nhập tài khoản hợp lệ để xem lịch sử và chuẩn bị '
            'thay đổi tiến trình.',
      );
    }

    final isEmpty = state.phase == ProgressViewPhase.empty;
    final livePhases = snapshot.phases
        .where((phase) => !phase.deleted)
        .toList();
    final liveMetrics = snapshot.metrics
        .where((metric) => !metric.deleted)
        .toList();
    final tombstoneMetrics = snapshot.metrics
        .where((metric) => metric.deleted)
        .toList();
    final visiblePhotos = snapshot.photos
        .where((photo) => photo.state != ProgressPhotoState.deleted)
        .toList();

    final editingPhase = _editingPhase == null
        ? null
        : livePhases
              .where((p) => p.id == _editingPhase!.id)
              .cast<ProgressGoalPhase?>()
              .firstOrNull;
    final editingMetric = _editingMetricDate == null
        ? null
        : snapshot.metricOn(_editingMetricDate!);
    final validEditingMetric = editingMetric != null && !editingMetric.deleted
        ? editingMetric
        : null;
    final restoringMetric = _restoringMetricDate == null
        ? null
        : snapshot.metricOn(_restoringMetricDate!);
    final validRestoringMetric =
        restoringMetric != null && restoringMetric.deleted
        ? restoringMetric
        : null;

    final message = state.message?.trim();
    final isConflict = state.draftPhase == ProgressDraftPhase.conflict;
    final isInvalid = state.draftPhase == ProgressDraftPhase.invalid;
    final showPreview =
        state.draftPhase == ProgressDraftPhase.preview && state.preview != null;

    return KeyedSubtree(
      key: ProgressLocalPanel.contentKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildHeaderCard(context, observed, state, renderedTick),
          if (message != null && message.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            NouraInlineMessage(
              key: ProgressLocalPanel.controllerMessageKey,
              message: message,
              tone: isConflict
                  ? NouraMessageTone.warning
                  : isInvalid
                  ? NouraMessageTone.error
                  : NouraMessageTone.warning,
            ),
            if (isConflict) ...[
              const SizedBox(height: AppSpacing.xs),
              NouraOutlinedButton(
                key: ProgressLocalPanel.conflictReloadButtonKey,
                label: 'Tải lại để cập nhật phiên bản',
                leadingIcon: Icons.refresh_rounded,
                isLoading: _isReloading,
                onPressed: _isBusy
                    ? null
                    : () => _handleReload(observed, state, renderedTick),
              ),
            ],
          ],
          if (!state.canPrepare) ...[
            const SizedBox(height: AppSpacing.md),
            const NouraInlineMessage(
              key: ProgressLocalPanel.readOnlyNoticeKey,
              tone: NouraMessageTone.warning,
              message:
                  'Chế độ chỉ đọc: chưa có lịch và múi giờ hợp lệ nên tạm '
                  'khóa chuẩn bị thay đổi. Hãy nhấn "Tải lại".',
            ),
          ],
          if (showPreview) ...[
            const SizedBox(height: AppSpacing.md),
            _buildPreviewCard(
              context,
              observed,
              state,
              renderedTick,
              state.preview!,
            ),
          ],
          if (isEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            NouraSurface(
              key: ProgressLocalPanel.emptyKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Chưa có dữ liệu tiến trình',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Khoảng ngày đang xem chưa có giai đoạn, chỉ số ngày '
                    'hoặc ảnh tiến trình nào.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
          ] else ...[
            const SizedBox(height: AppSpacing.md),
            _buildPhaseListCard(
              context,
              observed,
              state,
              renderedTick,
              livePhases,
            ),
            const SizedBox(height: AppSpacing.md),
            _buildMetricsListCard(
              context,
              observed,
              state,
              renderedTick,
              liveMetrics,
            ),
            const SizedBox(height: AppSpacing.md),
            _buildCompareSectionCard(
              context,
              observed,
              state,
              renderedTick,
              visiblePhotos,
            ),
          ],
          if (tombstoneMetrics.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            _buildTombstoneSectionCard(
              context,
              observed,
              state,
              renderedTick,
              tombstoneMetrics,
            ),
          ],
          if (state.canPrepare || !isEmpty) ...[
            if (editingPhase != null && state.canPrepare) ...[
              const SizedBox(height: AppSpacing.md),
              _buildPhaseEditFormCard(
                context,
                observed,
                state,
                renderedTick,
                editingPhase,
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            _buildPhaseCreateFormCard(context, observed, state, renderedTick),
            if (validEditingMetric != null && state.canPrepare) ...[
              const SizedBox(height: AppSpacing.md),
              _buildMetricEditFormCard(
                context,
                observed,
                state,
                renderedTick,
                validEditingMetric,
              ),
            ],
            if (validRestoringMetric != null && state.canPrepare) ...[
              const SizedBox(height: AppSpacing.md),
              _buildMetricRestoreFormCard(
                context,
                observed,
                state,
                renderedTick,
                validRestoringMetric,
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            _buildMetricCreateFormCard(context, observed, state, renderedTick),
          ],
        ],
      ),
    );
  }

  Widget _buildHeaderCard(
    BuildContext context,
    ProgressController observed,
    ProgressViewState state,
    int renderedTick,
  ) {
    final textTheme = Theme.of(context).textTheme;
    return NouraSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Tiến trình cục bộ', style: textTheme.titleLarge),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            'Khoảng xem: ${state.range.start.value} – ${state.range.end.value}',
            style: textTheme.bodyMedium,
          ),
          if (state.selectedPhaseId != null) ...[
            const SizedBox(height: AppSpacing.xxs),
            Text(
              'Giai đoạn đang chọn: ${state.selectedPhaseId} '
              '(v${state.selectedPhaseVersion ?? '-'})',
              style: textTheme.bodySmall,
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          NouraOutlinedButton(
            key: ProgressLocalPanel.reloadButtonKey,
            label: 'Tải lại',
            leadingIcon: Icons.refresh_rounded,
            isLoading: _isReloading,
            onPressed: _isBusy
                ? null
                : () => _handleReload(observed, state, renderedTick),
          ),
        ],
      ),
    );
  }

  Widget _buildPreviewCard(
    BuildContext context,
    ProgressController observed,
    ProgressViewState state,
    int renderedTick,
    ProgressLocalPreview preview,
  ) {
    final textTheme = Theme.of(context).textTheme;
    return NouraSurface(
      key: ProgressLocalPanel.previewSectionKey,
      color: AppColors.surfaceElevated,
      borderColor: AppColors.secondary,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            preview.title,
            key: ProgressLocalPanel.previewTitleKey,
            style: textTheme.titleMedium,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            preview.summary,
            key: ProgressLocalPanel.previewSummaryKey,
            style: textTheme.bodyLarge,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(_previewNoticeText(state), style: textTheme.bodySmall),
          if (preview.warningLabels.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Column(
              key: ProgressLocalPanel.previewWarningsKey,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (index, warning) in preview.warningLabels.indexed)
                  Padding(
                    padding: EdgeInsets.only(
                      top: index == 0 ? 0 : AppSpacing.xs,
                    ),
                    child: NouraInlineMessage(
                      tone: NouraMessageTone.warning,
                      message: warning,
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          NouraOutlinedButton(
            key: ProgressLocalPanel.cancelPreviewButtonKey,
            label: 'Hủy xem trước',
            leadingIcon: Icons.close_rounded,
            onPressed: _isBusy
                ? null
                : () => _handleCancelPreview(observed, state, renderedTick),
          ),
        ],
      ),
    );
  }

  Widget _buildPhaseListCard(
    BuildContext context,
    ProgressController observed,
    ProgressViewState state,
    int renderedTick,
    List<ProgressGoalPhase> livePhases,
  ) {
    final textTheme = Theme.of(context).textTheme;
    return NouraSurface(
      key: ProgressLocalPanel.phaseSectionKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Giai đoạn mục tiêu', style: textTheme.titleMedium),
          const SizedBox(height: AppSpacing.sm),
          if (livePhases.isEmpty)
            Text('Chưa có giai đoạn nào.', style: textTheme.bodyMedium)
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (index, phase) in livePhases.indexed) ...[
                  if (index > 0) const SizedBox(height: AppSpacing.sm),
                  _buildPhaseRow(context, observed, state, renderedTick, phase),
                ],
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildPhaseRow(
    BuildContext context,
    ProgressController observed,
    ProgressViewState state,
    int renderedTick,
    ProgressGoalPhase phase,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final isSelected =
        state.selectedPhaseId == phase.id &&
        state.selectedPhaseVersion == phase.version;
    final isSelectingThis = _selectingPhaseId == phase.id;

    return Container(
      key: ProgressLocalPanel.phaseRowKey(phase.id),
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: isSelected
            ? AppColors.surfaceSelected
            : AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(
          color: isSelected ? AppColors.primary : AppColors.divider,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(phase.name, style: textTheme.titleMedium),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            '${phase.range.start.value} – ${phase.range.end.value} · '
            'v${phase.version}',
            style: textTheme.bodySmall,
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text('Mục tiêu: ${phase.objective}', style: textTheme.bodyMedium),
          if (phase.note.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xxs),
            Text('Ghi chú: ${phase.note}', style: textTheme.bodySmall),
          ],
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              _ActionChipButton(
                key: ProgressLocalPanel.phaseSelectButtonKey(phase.id),
                label: isSelectingThis
                    ? 'Đang chọn...'
                    : isSelected
                    ? 'Đang xem giai đoạn'
                    : 'Xem giai đoạn',
                onPressed: _isBusy
                    ? null
                    : () => _handleSelectPhase(
                        observed,
                        state,
                        renderedTick,
                        phase,
                      ),
              ),
              _ActionChipButton(
                key: ProgressLocalPanel.phaseEditButtonKey(phase.id),
                label: 'Sửa giai đoạn',
                onPressed: !_isBusy && state.canPrepare
                    ? () => _handleStartEditPhase(
                        observed,
                        state,
                        renderedTick,
                        phase,
                      )
                    : null,
              ),
              _ActionChipButton(
                key: ProgressLocalPanel.phaseDeleteButtonKey(phase.id),
                label: 'Xóa giai đoạn',
                destructive: true,
                onPressed: !_isBusy && state.canPrepare
                    ? () => _handlePreparePhaseDelete(
                        observed,
                        state,
                        renderedTick,
                        phase,
                      )
                    : null,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMetricsListCard(
    BuildContext context,
    ProgressController observed,
    ProgressViewState state,
    int renderedTick,
    List<ProgressDailyMetric> liveMetrics,
  ) {
    final textTheme = Theme.of(context).textTheme;
    return NouraSurface(
      key: ProgressLocalPanel.metricSectionKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Chỉ số theo ngày', style: textTheme.titleMedium),
          const SizedBox(height: AppSpacing.sm),
          if (liveMetrics.isEmpty)
            Text(
              'Chưa có chỉ số ngày đang hoạt động trong khoảng này.',
              style: textTheme.bodyMedium,
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (index, metric) in liveMetrics.indexed) ...[
                  if (index > 0) const SizedBox(height: AppSpacing.sm),
                  _buildMetricRow(
                    context,
                    observed,
                    state,
                    renderedTick,
                    metric,
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildMetricRow(
    BuildContext context,
    ProgressController observed,
    ProgressViewState state,
    int renderedTick,
    ProgressDailyMetric metric,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final weightDisplay = metric.weight == null
        ? 'Chưa có'
        : '${metric.weight!.decimal} kg';
    final waistDisplay = metric.waist == null
        ? 'Chưa có'
        : '${metric.waist!.decimal} cm';

    return Container(
      key: ProgressLocalPanel.metricRowKey(metric.id),
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${metric.date.value} · v${metric.version}',
            style: textTheme.titleMedium,
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            'Cân nặng: $weightDisplay · Vòng eo: $waistDisplay',
            style: textTheme.bodyMedium,
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            'Múi giờ ghi nhận: ${metric.timezoneSnapshot}',
            style: textTheme.bodySmall,
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              _ActionChipButton(
                key: ProgressLocalPanel.metricEditButtonKey(metric.id),
                label: 'Sửa chỉ số',
                onPressed: !_isBusy && state.canPrepare
                    ? () => _handleStartEditMetric(
                        observed,
                        state,
                        renderedTick,
                        metric,
                      )
                    : null,
              ),
              _ActionChipButton(
                key: ProgressLocalPanel.metricDeleteButtonKey(metric.id),
                label: 'Xóa chỉ số',
                destructive: true,
                onPressed: !_isBusy && state.canPrepare
                    ? () => _handlePrepareMetricDelete(
                        observed,
                        state,
                        renderedTick,
                        metric,
                      )
                    : null,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTombstoneSectionCard(
    BuildContext context,
    ProgressController observed,
    ProgressViewState state,
    int renderedTick,
    List<ProgressDailyMetric> tombstones,
  ) {
    final textTheme = Theme.of(context).textTheme;
    return NouraSurface(
      key: ProgressLocalPanel.tombstoneSectionKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Bản ghi ngày đã xóa (khôi phục)', style: textTheme.titleMedium),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            'Các ngày này không còn trong danh sách đang hoạt động. '
            'Chọn khôi phục trực tiếp thay vì tạo mới đè lên.',
            style: textTheme.bodySmall,
          ),
          const SizedBox(height: AppSpacing.sm),
          for (final (index, row) in tombstones.indexed) ...[
            if (index > 0) const SizedBox(height: AppSpacing.xs),
            Container(
              key: ProgressLocalPanel.tombstoneRowKey(row.id),
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(AppRadii.control),
                border: Border.all(color: AppColors.divider),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${row.date.value} · Đã xóa · v${row.version}',
                    style: textTheme.bodyMedium,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  _ActionChipButton(
                    key: ProgressLocalPanel.tombstoneRestoreButtonKey(row.id),
                    label: 'Khôi phục ngày này',
                    onPressed: !_isBusy && state.canPrepare
                        ? () => _handleStartRestoreMetric(
                            observed,
                            state,
                            renderedTick,
                            row,
                          )
                        : null,
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCompareSectionCard(
    BuildContext context,
    ProgressController observed,
    ProgressViewState state,
    int renderedTick,
    List<ProgressPhoto> visiblePhotos,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final comparison = state.comparison;
    final canComparePhotos =
        !_isBusy && _selectedFirstPhoto != null && _selectedSecondPhoto != null;

    return NouraSurface(
      key: ProgressLocalPanel.compareSectionKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('So sánh hai mốc ngày', style: textTheme.titleMedium),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            key: ProgressLocalPanel.compareFirstDateFieldKey,
            controller: _compareFirstController,
            enabled: !_isBusy,
            decoration: const InputDecoration(
              labelText: 'Ngày mốc 1 (YYYY-MM-DD)',
              hintText: '2026-12-01',
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            key: ProgressLocalPanel.compareSecondDateFieldKey,
            controller: _compareSecondController,
            enabled: !_isBusy,
            decoration: const InputDecoration(
              labelText: 'Ngày mốc 2 (YYYY-MM-DD)',
              hintText: '2026-12-06',
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          NouraPrimaryButton(
            key: ProgressLocalPanel.compareButtonKey,
            label: 'So sánh hai ngày',
            onPressed: _isBusy
                ? null
                : () => _handleCompareDateText(observed, state, renderedTick),
          ),
          if (comparison != null) ...[
            const SizedBox(height: AppSpacing.md),
            Container(
              key: ProgressLocalPanel.comparisonResultKey,
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: AppColors.surfaceElevated,
                borderRadius: BorderRadius.circular(AppRadii.control),
                border: Border.all(color: AppColors.divider),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Kết quả: ${comparison.start.value} → '
                    '${comparison.end.value}',
                    style: textTheme.labelLarge,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    comparison.weightLabel,
                    key: ProgressLocalPanel.comparisonWeightLabelKey,
                    style: textTheme.bodyLarge,
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    comparison.waistLabel,
                    key: ProgressLocalPanel.comparisonWaistLabelKey,
                    style: textTheme.bodyLarge,
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          const Divider(),
          const SizedBox(height: AppSpacing.md),
          Column(
            key: ProgressLocalPanel.photoSectionKey,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Siêu dữ liệu ảnh tiến trình', style: textTheme.titleMedium),
              const SizedBox(height: AppSpacing.xs),
              NouraInlineMessage(
                key: ProgressLocalPanel.photoLabelKey,
                tone: NouraMessageTone.information,
                message: state.photoLabel,
              ),
              const SizedBox(height: AppSpacing.sm),
              if (state.photoPair.isNotEmpty) ...[
                Container(
                  key: ProgressLocalPanel.photoPairResultKey,
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSelected,
                    borderRadius: BorderRadius.circular(AppRadii.control),
                    border: Border.all(color: AppColors.primary),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Cặp siêu dữ liệu ảnh đã chọn',
                        style: textTheme.labelLarge,
                      ),
                      const SizedBox(height: AppSpacing.xxs),
                      for (final photo in state.photoPair)
                        Text(
                          '${photo.date.value} · ID: ${photo.id} · '
                          '${_photoStateLabel(photo.state)}',
                          style: textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              if (visiblePhotos.isEmpty)
                Text(
                  'Chưa có siêu dữ liệu ảnh nào trong khoảng đang xem.',
                  style: textTheme.bodySmall,
                )
              else ...[
                for (final (index, photo) in visiblePhotos.indexed) ...[
                  if (index > 0) const SizedBox(height: AppSpacing.xs),
                  _buildPhotoMetadataRow(
                    context,
                    observed,
                    state,
                    renderedTick,
                    photo,
                  ),
                ],
                const SizedBox(height: AppSpacing.sm),
                NouraOutlinedButton(
                  key: ProgressLocalPanel.comparePhotosButtonKey,
                  label: 'So sánh hai mốc ảnh đã chọn',
                  onPressed: canComparePhotos
                      ? () =>
                            _handleComparePhotos(observed, state, renderedTick)
                      : null,
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPhotoMetadataRow(
    BuildContext context,
    ProgressController observed,
    ProgressViewState state,
    int renderedTick,
    ProgressPhoto photo,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final isFirst = _selectedFirstPhoto?.id == photo.id;
    final isSecond = _selectedSecondPhoto?.id == photo.id;

    return Container(
      key: ProgressLocalPanel.photoRowKey(photo.id),
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: isFirst || isSecond
            ? AppColors.surfaceSelected
            : AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(
          color: isFirst || isSecond ? AppColors.primary : AppColors.divider,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${photo.date.value} · ${_photoStateLabel(photo.state)}',
            style: textTheme.bodyLarge,
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            'Mã ảnh: ${photo.id} · v${photo.version} (chỉ siêu dữ liệu)',
            style: textTheme.bodySmall,
          ),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              _ActionChipButton(
                key: ProgressLocalPanel.photoSelectFirstKey(photo.id),
                label: isFirst ? 'Đã chọn mốc 1' : 'Chọn mốc 1',
                selected: isFirst,
                onPressed: _isBusy
                    ? null
                    : () {
                        if (!_isRendered(observed, state, renderedTick)) return;
                        setState(() => _selectedFirstPhoto = photo);
                      },
              ),
              _ActionChipButton(
                key: ProgressLocalPanel.photoSelectSecondKey(photo.id),
                label: isSecond ? 'Đã chọn mốc 2' : 'Chọn mốc 2',
                selected: isSecond,
                onPressed: _isBusy
                    ? null
                    : () {
                        if (!_isRendered(observed, state, renderedTick)) return;
                        setState(() => _selectedSecondPhoto = photo);
                      },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPhaseCreateFormCard(
    BuildContext context,
    ProgressController observed,
    ProgressViewState state,
    int renderedTick,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final enabled = !_isBusy && state.canPrepare;
    return NouraSurface(
      key: ProgressLocalPanel.phaseCreateFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Chuẩn bị tạo giai đoạn mới', style: textTheme.titleMedium),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            key: ProgressLocalPanel.phaseCreateStartFieldKey,
            controller: _createPhaseStartController,
            enabled: enabled,
            decoration: const InputDecoration(
              labelText: 'Ngày bắt đầu (YYYY-MM-DD)',
              hintText: '2026-12-13',
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            key: ProgressLocalPanel.phaseCreateEndFieldKey,
            controller: _createPhaseEndController,
            enabled: enabled,
            decoration: const InputDecoration(
              labelText: 'Ngày kết thúc (YYYY-MM-DD)',
              hintText: '2026-12-20',
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            key: ProgressLocalPanel.phaseCreateNameFieldKey,
            controller: _createPhaseNameController,
            enabled: enabled,
            decoration: const InputDecoration(labelText: 'Tên giai đoạn'),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            key: ProgressLocalPanel.phaseCreateObjectiveFieldKey,
            controller: _createPhaseObjectiveController,
            enabled: enabled,
            decoration: const InputDecoration(labelText: 'Mục tiêu'),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            key: ProgressLocalPanel.phaseCreateNoteFieldKey,
            controller: _createPhaseNoteController,
            enabled: enabled,
            decoration: const InputDecoration(
              labelText: 'Ghi chú (tùy chọn)',
              helperText: 'Để trống nếu không cần ghi chú.',
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          NouraPrimaryButton(
            key: ProgressLocalPanel.phaseCreateSubmitKey,
            label: 'Xem trước tạo giai đoạn',
            onPressed: enabled
                ? () => _handlePreparePhaseCreate(observed, state, renderedTick)
                : null,
          ),
        ],
      ),
    );
  }

  Widget _buildPhaseEditFormCard(
    BuildContext context,
    ProgressController observed,
    ProgressViewState state,
    int renderedTick,
    ProgressGoalPhase phase,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final enabled = !_isBusy && state.canPrepare;
    return NouraSurface(
      key: ProgressLocalPanel.phaseEditFormKey,
      borderColor: AppColors.primary,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Chuẩn bị sửa giai đoạn (${phase.name} · v${phase.version})',
            style: textTheme.titleMedium,
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            key: ProgressLocalPanel.phaseEditStartFieldKey,
            controller: _editPhaseStartController,
            enabled: enabled,
            decoration: const InputDecoration(
              labelText: 'Ngày bắt đầu mới (YYYY-MM-DD)',
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            key: ProgressLocalPanel.phaseEditEndFieldKey,
            controller: _editPhaseEndController,
            enabled: enabled,
            decoration: const InputDecoration(
              labelText: 'Ngày kết thúc mới (YYYY-MM-DD)',
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            key: ProgressLocalPanel.phaseEditNameFieldKey,
            controller: _editPhaseNameController,
            enabled: enabled,
            decoration: const InputDecoration(labelText: 'Tên giai đoạn'),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            key: ProgressLocalPanel.phaseEditObjectiveFieldKey,
            controller: _editPhaseObjectiveController,
            enabled: enabled,
            decoration: const InputDecoration(labelText: 'Mục tiêu'),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            key: ProgressLocalPanel.phaseEditNoteFieldKey,
            controller: _editPhaseNoteController,
            enabled: enabled,
            decoration: const InputDecoration(labelText: 'Ghi chú'),
          ),
          const SizedBox(height: AppSpacing.md),
          NouraPrimaryButton(
            key: ProgressLocalPanel.phaseEditSubmitKey,
            label: 'Xem trước sửa giai đoạn',
            onPressed: enabled
                ? () => _handlePreparePhaseEdit(
                    observed,
                    state,
                    renderedTick,
                    phase,
                  )
                : null,
          ),
          const SizedBox(height: AppSpacing.xs),
          NouraOutlinedButton(
            key: ProgressLocalPanel.phaseEditCancelKey,
            label: 'Đóng sửa giai đoạn',
            onPressed: _isBusy
                ? null
                : () {
                    if (!_isRendered(observed, state, renderedTick)) return;
                    setState(_clearEditPhaseState);
                  },
          ),
        ],
      ),
    );
  }

  Widget _buildMetricCreateFormCard(
    BuildContext context,
    ProgressController observed,
    ProgressViewState state,
    int renderedTick,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final enabled = !_isBusy && state.canPrepare;
    return NouraSurface(
      key: ProgressLocalPanel.metricCreateFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Chuẩn bị tạo chỉ số ngày mới', style: textTheme.titleMedium),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            'Dùng dấu chấm cho số thập phân, tối đa 2 chữ số thập phân '
            '(ví dụ: 70.50). Để trống ô tùy chọn nếu không ghi chỉ số đó.',
            style: textTheme.bodySmall,
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            key: ProgressLocalPanel.metricCreateDateFieldKey,
            controller: _createMetricDateController,
            enabled: enabled,
            decoration: const InputDecoration(
              labelText: 'Ngày ghi nhận (YYYY-MM-DD)',
              hintText: '2026-12-05',
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            key: ProgressLocalPanel.metricCreateWeightFieldKey,
            controller: _createMetricWeightController,
            enabled: enabled,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Cân nặng (kg, tùy chọn)',
              hintText: '70.50',
              helperText: 'Để trống để bỏ qua cân nặng.',
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            key: ProgressLocalPanel.metricCreateWaistFieldKey,
            controller: _createMetricWaistController,
            enabled: enabled,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Vòng eo (cm, tùy chọn)',
              hintText: '79.50',
              helperText: 'Để trống để bỏ qua vòng eo.',
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          NouraPrimaryButton(
            key: ProgressLocalPanel.metricCreateSubmitKey,
            label: 'Xem trước tạo chỉ số',
            onPressed: enabled
                ? () =>
                      _handlePrepareMetricCreate(observed, state, renderedTick)
                : null,
          ),
        ],
      ),
    );
  }

  Widget _buildMetricEditFormCard(
    BuildContext context,
    ProgressController observed,
    ProgressViewState state,
    int renderedTick,
    ProgressDailyMetric row,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final enabled = !_isBusy && state.canPrepare;
    final currentWeight = row.weight == null
        ? 'Chưa có'
        : '${row.weight!.decimal} kg';
    final currentWaist = row.waist == null
        ? 'Chưa có'
        : '${row.waist!.decimal} cm';

    return NouraSurface(
      key: ProgressLocalPanel.metricEditFormKey,
      borderColor: AppColors.primary,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Chuẩn bị sửa chỉ số ngày ${row.date.value} (v${row.version})',
            style: textTheme.titleMedium,
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            'Để trống ô nhập sẽ giữ nguyên giá trị hiện tại, không tự xóa. '
            'Bật nút xóa tương ứng nếu muốn xóa chỉ số. Dùng dấu chấm, tối đa '
            '2 số thập phân.',
            style: textTheme.bodySmall,
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            key: ProgressLocalPanel.metricEditWeightFieldKey,
            controller: _editMetricWeightController,
            enabled: enabled && !_editClearWeight,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Cân nặng mới (kg)',
              hintText: '71.25',
              helperText: _editClearWeight
                  ? 'Sẽ xóa cân nặng hiện tại ($currentWeight).'
                  : 'Để trống để giữ nguyên ($currentWeight).',
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          _ClearIntentToggle(
            key: ProgressLocalPanel.metricEditClearWeightKey,
            label: 'Xóa cân nặng',
            checked: _editClearWeight,
            enabled: enabled,
            onToggle: () {
              if (!_isRendered(observed, state, renderedTick)) return;
              setState(() {
                _editClearWeight = !_editClearWeight;
                if (_editClearWeight) _editMetricWeightController.clear();
              });
            },
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            key: ProgressLocalPanel.metricEditWaistFieldKey,
            controller: _editMetricWaistController,
            enabled: enabled && !_editClearWaist,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Vòng eo mới (cm)',
              hintText: '78.50',
              helperText: _editClearWaist
                  ? 'Sẽ xóa vòng eo hiện tại ($currentWaist).'
                  : 'Để trống để giữ nguyên ($currentWaist).',
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          _ClearIntentToggle(
            key: ProgressLocalPanel.metricEditClearWaistKey,
            label: 'Xóa vòng eo',
            checked: _editClearWaist,
            enabled: enabled,
            onToggle: () {
              if (!_isRendered(observed, state, renderedTick)) return;
              setState(() {
                _editClearWaist = !_editClearWaist;
                if (_editClearWaist) _editMetricWaistController.clear();
              });
            },
          ),
          const SizedBox(height: AppSpacing.md),
          NouraPrimaryButton(
            key: ProgressLocalPanel.metricEditSubmitKey,
            label: 'Xem trước sửa chỉ số',
            onPressed: enabled
                ? () => _handlePrepareMetricEdit(observed, state, renderedTick)
                : null,
          ),
          const SizedBox(height: AppSpacing.xs),
          NouraOutlinedButton(
            key: ProgressLocalPanel.metricEditCancelKey,
            label: 'Đóng sửa chỉ số',
            onPressed: _isBusy
                ? null
                : () {
                    if (!_isRendered(observed, state, renderedTick)) return;
                    setState(_clearEditMetricState);
                  },
          ),
        ],
      ),
    );
  }

  Widget _buildMetricRestoreFormCard(
    BuildContext context,
    ProgressController observed,
    ProgressViewState state,
    int renderedTick,
    ProgressDailyMetric tombstone,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final enabled = !_isBusy && state.canPrepare;
    return NouraSurface(
      key: ProgressLocalPanel.metricRestoreFormKey,
      borderColor: AppColors.secondary,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Chuẩn bị khôi phục ngày ${tombstone.date.value} '
            '(v${tombstone.version})',
            style: textTheme.titleMedium,
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            'Nhập ít nhất một chỉ số để khôi phục bản ghi đã xóa. Dùng dấu '
            'chấm, tối đa 2 số thập phân.',
            style: textTheme.bodySmall,
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            key: ProgressLocalPanel.metricRestoreWeightFieldKey,
            controller: _restoreMetricWeightController,
            enabled: enabled,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Cân nặng khôi phục (kg, tùy chọn)',
              hintText: '70.50',
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            key: ProgressLocalPanel.metricRestoreWaistFieldKey,
            controller: _restoreMetricWaistController,
            enabled: enabled,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Vòng eo khôi phục (cm, tùy chọn)',
              hintText: '79.50',
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          NouraPrimaryButton(
            key: ProgressLocalPanel.metricRestoreSubmitKey,
            label: 'Xem trước khôi phục chỉ số',
            onPressed: enabled
                ? () =>
                      _handlePrepareMetricRestore(observed, state, renderedTick)
                : null,
          ),
          const SizedBox(height: AppSpacing.xs),
          NouraOutlinedButton(
            key: ProgressLocalPanel.metricRestoreCancelKey,
            label: 'Đóng khôi phục',
            onPressed: _isBusy
                ? null
                : () {
                    if (!_isRendered(observed, state, renderedTick)) return;
                    setState(_clearRestoreMetricState);
                  },
          ),
        ],
      ),
    );
  }
}

class _ActionChipButton extends StatelessWidget {
  const _ActionChipButton({
    required this.label,
    required this.onPressed,
    this.selected = false,
    this.destructive = false,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool selected;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final foreground = !enabled
        ? AppColors.textDisabled
        : destructive
        ? AppColors.error
        : selected
        ? AppColors.onPrimary
        : AppColors.primary;
    final background = !enabled
        ? AppColors.background
        : selected
        ? AppColors.primary
        : AppColors.surfacePrimary;
    final borderColor = !enabled
        ? AppColors.divider
        : destructive
        ? AppColors.error
        : selected
        ? AppColors.primary
        : AppColors.borderStrong;

    return OutlinedButton(
      onPressed: onPressed,
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(
          Size(AppSizes.touchTarget, AppSizes.touchTarget),
        ),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.xs,
          ),
        ),
        foregroundColor: WidgetStatePropertyAll(foreground),
        backgroundColor: WidgetStatePropertyAll(background),
        side: WidgetStatePropertyAll(BorderSide(color: borderColor)),
        shape: const WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(AppRadii.control)),
          ),
        ),
      ),
      child: Text(label),
    );
  }
}

class _ClearIntentToggle extends StatelessWidget {
  const _ClearIntentToggle({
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
        ? AppColors.divider
        : checked
        ? AppColors.warning
        : AppColors.borderStrong;
    final bgColor = !enabled
        ? AppColors.background
        : checked
        ? AppColors.warning.withValues(alpha: 0.10)
        : AppColors.surfacePrimary;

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
                        ? AppColors.textDisabled
                        : checked
                        ? AppColors.warning
                        : AppColors.textSecondary,
                    size: AppSizes.iconMedium,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      label,
                      style: textTheme.bodyMedium?.copyWith(
                        color: !enabled
                            ? AppColors.textDisabled
                            : AppColors.textPrimary,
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
