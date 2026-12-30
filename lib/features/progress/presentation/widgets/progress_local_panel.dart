import '../../../../core/widgets/progress_value_picker.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/noura_buttons.dart';
import '../../../../core/widgets/noura_empty_state.dart';
import '../../../../core/widgets/noura_inline_message.dart';
import '../../../../core/widgets/noura_surface.dart';
import 'measurement_sentence_panel.dart';
import '../../application/progress_controller.dart';
import '../../domain/progress.dart';
import 'progress_day_label.dart';
import 'progress_display.dart';
import 'progress_phase_card.dart';
import 'progress_overview.dart';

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
    this.timezoneSetup,
    this.onShowConfirmation,
    this.onDeletePhase,
    this.onDeleteMeasurement,
    this.onSaveManual,
    this.onReview,
    this.onSelectSection,
    this.section,
    super.key,
  });

  final ProgressController controller;

  /// Copy-only flag for hosts that render a separate server-confirmation
  /// section below this panel. Never enables local writes or alters
  /// `state.canCommit`.
  final bool serverConfirmationAvailable;
  final Widget? Function()? timezoneSetup;
  final VoidCallback? onShowConfirmation;
  final ValueChanged<ProgressDailyMetric>? onDeleteMeasurement;
  final ValueChanged<ProgressGoalPhase>? onDeletePhase;
  final Future<void> Function(ProgressLocalPreview)? onSaveManual;
  final VoidCallback? onReview;
  final ValueChanged<ProgressSection>? onSelectSection;

  /// Standalone diagnostics use the full list. The app selects one task.
  final ProgressSection? section;

  static const serverConfirmationAvailableCopy =
      'Chưa lưu · Kiểm tra rồi chuyển đến bước xác nhận.';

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
  final _createForm = GlobalKey();
  final _phaseDetail = GlobalKey();
  final _newPhase = GlobalKey();
  final _formError = GlobalKey();
  Key? _invalidForm;
  bool get _direct =>
      widget.onSaveManual != null && widget.serverConfirmationAvailable;
  bool get _lockedForSave => _direct && widget.controller.state.preview != null;

  ProgressDate? _defaultDate(ProgressController observed) {
    final today = observed.measurementToday;
    final range = observed.state.range;
    if (today == null || today.compareTo(range.start) < 0) return null;
    return range.contains(today) ? today : range.end;
  }

  String _entryDate(ProgressController observed) =>
      _createMetricDateController.text.isEmpty && _direct
      ? _defaultDate(observed)?.value ?? ''
      : _calendarInput(_createMetricDateController.text);

  ProgressDailyMetric? _existing(ProgressController observed) {
    if (!_direct) return null;
    final day = _entryDate(observed);
    return observed.state.snapshot?.metrics
        .where((m) => !m.deleted && m.date.value == day)
        .firstOrNull;
  }

  void _fillExisting(ProgressController observed) {
    final existing = _existing(observed);
    _createMetricWeightController.text =
        existing?.weight?.decimal.replaceAll('.', ',') ?? '';
    _createMetricWaistController.text =
        existing?.waist?.decimal.replaceAll('.', ',') ?? '';
  }

  void _openEntry(ProgressController observed) {
    setState(() {
      _invalidForm = null;
      _clearEditMetricState();
      if (_createMetricWeightController.text.isEmpty &&
          _createMetricWaistController.text.isEmpty) {
        _fillExisting(observed);
      }
      _creating = true;
    });
    _show(_createForm);
  }

  void _finishManual(ProgressController observed, Key form, bool prepared) {
    if (!_direct) {
      _showResult(observed);
      return;
    }
    if (!mounted || !identical(observed, widget.controller)) return;
    final draft = observed.state.preview;
    if (!prepared || draft == null) {
      if (observed.state.draftPhase == ProgressDraftPhase.invalid &&
          observed.state.canPrepare) {
        setState(() => _invalidForm = form);
        _show(_formError);
      } else {
        _show(_message);
      }
      return;
    }
    _invalidForm = null;
    FocusScope.of(context).unfocus();
    final snapshot = observed.state.snapshot;
    final metric = draft.metric;
    if (draft.operation == ProgressLocalOperation.metricPatch &&
        metric != null) {
      final before = snapshot?.metricOn(metric.date);
      if (before?.weight == metric.weight && before?.waist == metric.waist) {
        observed.cancelPreview();
        ScaffoldMessenger.maybeOf(context)
          ?..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(content: Text('Số đo chưa thay đổi.')));
        return;
      }
    }
    // The explicit Save tap is bound to this immutable draft only.
    unawaited(
      widget.onSaveManual!(draft).then((_) {
        if (!mounted || !identical(observed, widget.controller)) return;
        final after = observed.state;
        if (identical(snapshot, after.snapshot) &&
            (after.preview == null || identical(draft, after.preview))) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && identical(after, widget.controller.state)) {
              widget.onShowConfirmation?.call();
            }
          });
        } else if (after.selectedPhaseId == draft.goalPhase?.id &&
            draft.goalPhase != null &&
            after.selectedPhaseVersion == draft.goalPhase?.version) {
          _show(_phaseDetail);
        }
      }),
    );
  }

  List<Widget> _inlineError(ProgressViewState state, Key form) => [
    if (_direct &&
        state.canPrepare &&
        _invalidForm == form &&
        state.draftPhase == ProgressDraftPhase.invalid &&
        state.message != null) ...[
      NouraInlineMessage(
        key: _formError,
        message: _friendlyError(state.message!)!,
        tone: NouraMessageTone.error,
      ),
      const SizedBox(height: AppSpacing.sm),
    ],
  ];

  String? _friendlyError(String? text) => switch (text?.trim()) {
    'Nhập số với dấu chấm, tối đa 2 số thập phân.' =>
      'Số đo chưa hợp lệ. $_decimalHelp Ví dụ 70,5 hoặc 70.5.',
    'Giá trị phải lớn hơn 0 và tối đa 1000.00.' =>
      'Số đo phải lớn hơn 0 và không vượt quá 1000.',
    final other => other,
  };
  bool _creating = false;
  final _editPhaseForm = GlobalKey();
  final _editMetricForm = GlobalKey();
  final _restoreForm = GlobalKey();
  final _preview = GlobalKey();
  final _message = GlobalKey();

  // Jump only after an explicit tap. A session or snapshot replacement must
  // never redirect the user to a different account's form.
  void _show(GlobalKey target) {
    final current = widget.controller;
    final snapshot = current.state.snapshot;
    FocusScope.of(context).unfocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !identical(current, widget.controller) ||
          !identical(snapshot, current.state.snapshot)) {
        return;
      }
      final destination = target.currentContext;
      if (destination != null) {
        Scrollable.ensureVisible(destination);
      }
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _showResult(ProgressController controller) {
    _show(controller.state.preview != null ? _preview : _message);
  }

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
    if (_selectedFirstPhoto case final photo?) {
      if (!widget.controller.occupiesPhotoSlot(photo) ||
          widget.controller.photoTemporarilyHidden(photo)) {
        _selectedFirstPhoto = null;
      }
    }
    if (_selectedSecondPhoto case final photo?) {
      if (!widget.controller.occupiesPhotoSlot(photo) ||
          widget.controller.photoTemporarilyHidden(photo)) {
        _selectedSecondPhoto = null;
      }
    }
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
      // A background album refresh must not erase unsent form text. A
      // session rebind always clears the snapshot before the next read.
      final old = _trackedSnapshot;
      if (old != null &&
          nextState.canPrepare &&
          nextState.snapshot?.sameFormTargets(old) == true) {
        _selectedFirstPhoto = null;
        _selectedSecondPhoto = null;
      } else {
        _resetLocalFormState();
      }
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
    _invalidForm = null;
    _creating = false;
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
    _invalidForm = null;
    _editingPhase = null;
    _editPhaseStartController.clear();
    _editPhaseEndController.clear();
    _editPhaseNameController.clear();
    _editPhaseObjectiveController.clear();
    _editPhaseNoteController.clear();
  }

  void _clearEditMetricState() {
    _invalidForm = null;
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
    int renderedTick, {
    bool resetRange = false,
  }) async {
    if (_isBusy ||
        _lockedForSave ||
        !_isRendered(observed, rendered, renderedTick)) {
      return;
    }
    final token = ++_asyncOpToken;
    setState(() => _isReloading = true);
    try {
      _startingUiAsyncOp = true;
      _loadingEmitsDuringStart = 0;
      final Future<void> op;
      try {
        op = resetRange ? observed.resetRange() : observed.reload();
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
    if (_isBusy ||
        _lockedForSave ||
        !_isRendered(observed, rendered, renderedTick)) {
      return;
    }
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
      if (await op &&
          mounted &&
          identical(widget.controller, observed) &&
          observed.state.selectedPhaseId == phase.id &&
          observed.state.selectedPhaseVersion == phase.version) {
        _show(_phaseDetail);
      }
    } finally {
      if (mounted &&
          identical(widget.controller, observed) &&
          _asyncOpToken == token) {
        setState(() => _selectingPhaseId = null);
      }
    }
  }

  String _calendarInput(String value) {
    final parsed = RegExp(
      r'^(\d{1,2})/(\d{1,2})/(\d{4})$',
    ).firstMatch(value.trim());
    if (parsed == null) return value;
    return '${parsed[3]}-${parsed[2]!.padLeft(2, '0')}-${parsed[1]!.padLeft(2, '0')}';
  }

  void _handleCompareDateText(
    ProgressController observed,
    ProgressViewState rendered,
    int renderedTick,
  ) {
    if (_isBusy || !_isRendered(observed, rendered, renderedTick)) return;
    observed.compareDateText(
      _calendarInput(_compareFirstController.text),
      _calendarInput(_compareSecondController.text),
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
      _invalidForm = null;
      _editingPhase = phase;
      _editPhaseStartController.text = _direct
          ? phase.range.start.displayDay
          : phase.range.start.value;
      _editPhaseEndController.text = _direct
          ? phase.range.end.displayDay
          : phase.range.end.value;
      _editPhaseNameController.text = phase.name;
      _editPhaseObjectiveController.text = phase.objective;
      _editPhaseNoteController.text = phase.note;
    });
    _show(_editPhaseForm);
  }

  void _handlePreparePhaseCreate(
    ProgressController observed,
    ProgressViewState rendered,
    int renderedTick,
  ) {
    if (_isBusy ||
        _lockedForSave ||
        !rendered.canPrepare ||
        !_isRendered(observed, rendered, renderedTick)) {
      return;
    }
    final prepared = observed.preparePhaseText(
      expectedVersion: 0,
      startDate: _calendarInput(_createPhaseStartController.text),
      endDate: _calendarInput(_createPhaseEndController.text),
      name: _createPhaseNameController.text,
      objective: _createPhaseObjectiveController.text,
      note: _createPhaseNoteController.text,
    );
    _finishManual(observed, ProgressLocalPanel.phaseCreateFormKey, prepared);
  }

  void _handlePreparePhaseEdit(
    ProgressController observed,
    ProgressViewState rendered,
    int renderedTick,
    ProgressGoalPhase phase,
  ) {
    if (_isBusy ||
        _lockedForSave ||
        !rendered.canPrepare ||
        !_isRendered(observed, rendered, renderedTick)) {
      return;
    }
    final prepared = observed.preparePhaseText(
      id: phase.id,
      expectedVersion: phase.version,
      startDate: _calendarInput(_editPhaseStartController.text),
      endDate: _calendarInput(_editPhaseEndController.text),
      name: _editPhaseNameController.text,
      objective: _editPhaseObjectiveController.text,
      note: _editPhaseNoteController.text,
    );
    _finishManual(observed, ProgressLocalPanel.phaseEditFormKey, prepared);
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
    if (widget.onDeletePhase != null) {
      widget.onDeletePhase!(phase);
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
    _showResult(observed);
  }

  void _handleStartEditMetric(
    ProgressController observed,
    ProgressViewState rendered,
    int renderedTick,
    ProgressDailyMetric selectedRow, {
    bool prefill = true,
  }) {
    if (_isBusy ||
        !rendered.canPrepare ||
        !_isRendered(observed, rendered, renderedTick)) {
      return;
    }
    final latest = rendered.snapshot?.metricOn(selectedRow.date);
    if (latest == null || latest.deleted) return;
    setState(() {
      _clearRestoreMetricState();
      _invalidForm = null;
      _editingMetricDate = latest.date;
      _editMetricWeightController.text = _direct && prefill
          ? latest.weight?.decimal.replaceAll('.', ',') ?? ''
          : '';
      _editMetricWaistController.text = _direct && prefill
          ? latest.waist?.decimal.replaceAll('.', ',') ?? ''
          : '';
      _editClearWeight = false;
      _editClearWaist = false;
    });
    _show(_editMetricForm);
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
    _show(_restoreForm);
  }

  // Translate the decimal mark only. Multiple marks remain multiple dots,
  // so the existing canonical validator rejects them without losing digits.
  ProgressFieldInput _manualMeasurement(String text) => text.isEmpty
      ? const ProgressFieldInput.unchanged()
      : ProgressFieldInput.set(text.replaceAll(',', '.'));

  static const _decimalHelp =
      'Dùng dấu phẩy hoặc dấu chấm và tối đa 2 chữ số sau dấu thập phân.';

  void _handlePrepareMetricCreate(
    ProgressController observed,
    ProgressViewState rendered,
    int renderedTick,
  ) {
    if (_isBusy ||
        _lockedForSave ||
        !rendered.canPrepare ||
        !_isRendered(observed, rendered, renderedTick)) {
      return;
    }
    final weightText = _createMetricWeightController.text;
    final waistText = _createMetricWaistController.text;
    final date = _entryDate(observed);
    final existing = _existing(observed);
    // A deleted day keeps its original ID and version but no measurements.
    // Re-entering that date writes only the newly supplied values.
    final deleted = widget.section == ProgressSection.daily
        ? rendered.snapshot?.metrics
              .where((m) => m.deleted && m.date.value == date)
              .firstOrNull
        : null;
    final prepared = observed.prepareMetricText(
      dateText: date,
      operation: existing != null
          ? ProgressMetricOperation.patch
          : deleted == null
          ? ProgressMetricOperation.create
          : ProgressMetricOperation.restore,
      expectedVersion: existing?.version ?? deleted?.version ?? 0,
      weight: _manualMeasurement(weightText),
      waist: _manualMeasurement(waistText),
    );
    _finishManual(observed, ProgressLocalPanel.metricCreateFormKey, prepared);
  }

  void _handlePrepareMetricEdit(
    ProgressController observed,
    ProgressViewState rendered,
    int renderedTick,
  ) {
    if (_isBusy ||
        _lockedForSave ||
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
        : _manualMeasurement(_editMetricWeightController.text);
    final waistInput = _editClearWaist
        ? const ProgressFieldInput.clear()
        : _manualMeasurement(_editMetricWaistController.text);
    final prepared = observed.prepareMetricText(
      dateText: currentRow.date.value,
      operation: ProgressMetricOperation.patch,
      expectedVersion: currentRow.version,
      weight: weightInput,
      waist: waistInput,
    );
    if (_editClearWeight || _editClearWaist) {
      _showResult(observed);
    } else {
      _finishManual(observed, ProgressLocalPanel.metricEditFormKey, prepared);
    }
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
    if (currentRow == null ||
        currentRow.deleted ||
        !identical(currentRow, selectedRow)) {
      return;
    }
    if (widget.onDeleteMeasurement != null) {
      if (!widget.serverConfirmationAvailable || rendered.preview != null) {
        return;
      }
      FocusScope.of(context).unfocus();
      widget.onDeleteMeasurement!(currentRow);
      return;
    }
    observed.prepareMetricText(
      dateText: currentRow.date.value,
      operation: ProgressMetricOperation.delete,
      expectedVersion: currentRow.version,
    );
    _showResult(observed);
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
      weight: _manualMeasurement(weightText),
      waist: _manualMeasurement(waistText),
    );
    _showResult(observed);
  }

  void _handleCancelPreview(
    ProgressController observed,
    ProgressViewState rendered,
    int renderedTick,
  ) {
    if (_isBusy || !_isRendered(observed, rendered, renderedTick)) return;
    observed.cancelPreview();
  }

  String _photoStateLabel(ProgressPhoto photo) {
    if (widget.controller.photoTemporarilyHidden(photo)) {
      return 'Tạm ẩn · Chờ xác minh xóa';
    }
    return switch (photo.state) {
      ProgressPhotoState.reserved => 'Đã giữ chỗ',
      ProgressPhotoState.uploading => 'Đang tải lên',
      ProgressPhotoState.processing => 'Đang xử lý',
      ProgressPhotoState.ready => 'Sẵn sàng',
      ProgressPhotoState.failed => 'Lỗi',
      ProgressPhotoState.deletePending => 'Chờ xóa',
      ProgressPhotoState.deleted => 'Đã xóa',
    };
  }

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
            widget.section == null ? AppSpacing.md : 0,
            AppSpacing.md,
            widget.section == null ? AppSpacing.md : 0,
            AppSpacing.md + bottomInset,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.section == null || !widget.serverConfirmationAvailable)
                NouraInlineMessage(
                  key: ProgressLocalPanel.writeGateKey,
                  tone: NouraMessageTone.information,
                  message: _writeNoticeText(state),
                ),
              if (widget.section == null || !widget.serverConfirmationAvailable)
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
        title: 'Đăng nhập để xem tiến trình',
        message:
            'Sau khi đăng nhập, bạn có thể xem lại số đo, ảnh và các giai đoạn mục tiêu.',
      ),
      ProgressViewPhase.unavailable => NouraEmptyState(
        key: ProgressLocalPanel.unavailableKey,
        icon: Icons.link_off_rounded,
        tone: NouraFeedbackTone.information,
        title: 'Chưa thể mở tiến trình',
        message: state.message ?? 'Chưa kết nối nguồn tiến trình.',
      ),
      ProgressViewPhase.loading => const NouraEmptyState(
        key: ProgressLocalPanel.loadingKey,
        icon: Icons.hourglass_top_rounded,
        isLoading: true,
        title: 'Đang tải tiến trình',
        message: 'Đang tải số đo và các giai đoạn mục tiêu.',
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
            onPressed: _isBusy || _lockedForSave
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
        title: 'Đăng nhập để xem tiến trình',
        message:
            'Sau khi đăng nhập, bạn có thể xem lại số đo, ảnh và các giai đoạn mục tiêu.',
      );
    }

    final isEmpty = state.phase == ProgressViewPhase.empty;
    final daily =
        widget.section == null || widget.section == ProgressSection.daily;
    final phases =
        widget.section == null || widget.section == ProgressSection.phases;
    final livePhases = snapshot.phases
        .where((phase) => !phase.deleted)
        .toList();
    final liveMetrics = snapshot.metrics
        .where((metric) => !metric.deleted)
        .toList();
    if (widget.section != null) {
      liveMetrics.sort((a, b) => b.date.compareTo(a.date));
    }
    final today = observed.measurementToday;
    final manualVisible =
        widget.section == null || liveMetrics.isEmpty || _creating;
    final tombstoneMetrics = widget.section == null
        ? snapshot.metrics.where((metric) => metric.deleted).toList()
        : const <ProgressDailyMetric>[];
    final visiblePhotos = snapshot.photos
        .where(observed.occupiesPhotoSlot)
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

    final timezoneSetup = state.canPrepare
        ? null
        : widget.timezoneSetup?.call();
    final needsReload = !state.canPrepare && timezoneSetup == null;
    // The timer and a read just before its callback can report the same expiry.
    // Merge only calendar messages, preserving unrelated errors and conflicts.
    final calendarNotice = needsReload
        ? switch (state.message) {
            'Lịch đã hết hạn. Hãy tải lại trước khi chuẩn bị thay đổi.' ||
            'Cần tải lại lịch và múi giờ.' ||
            'Cần tải lại lịch và múi giờ trước khi chuẩn bị thay đổi.' =>
              'Thông tin ngày đã hết hạn. Tải lại để tiếp tục chỉnh sửa.',
            _ => null,
          }
        : null;
    final message = calendarNotice == null
        ? _friendlyError(state.message)
        : null;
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
          _buildHeaderCard(
            context,
            observed,
            state,
            renderedTick,
            showRefresh: !needsReload,
          ),
          if (message != null &&
              message.isNotEmpty &&
              !(_direct &&
                  isInvalid &&
                  _invalidForm != null &&
                  state.canPrepare)) ...[
            const SizedBox(height: AppSpacing.md),
            KeyedSubtree(
              key: _message,
              child: NouraInlineMessage(
                key: ProgressLocalPanel.controllerMessageKey,
                message: message,
                tone: isConflict
                    ? NouraMessageTone.warning
                    : isInvalid
                    ? NouraMessageTone.error
                    : NouraMessageTone.warning,
              ),
            ),
            if (isConflict) ...[
              const SizedBox(height: AppSpacing.xs),
              NouraOutlinedButton(
                key: ProgressLocalPanel.conflictReloadButtonKey,
                label: 'Tải dữ liệu mới nhất',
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
            if (timezoneSetup != null)
              timezoneSetup
            else ...[
              Semantics(
                liveRegion: true,
                child: NouraInlineMessage(
                  key: ProgressLocalPanel.readOnlyNoticeKey,
                  tone: NouraMessageTone.warning,
                  message:
                      calendarNotice ??
                      'Chưa xác định được ngày và múi giờ tài khoản. Tải lại để tiếp tục chỉnh sửa.',
                ),
              ),
              if (widget.section != null) ...[
                const SizedBox(height: AppSpacing.xs),
                _reloadButton(observed, state, renderedTick),
              ],
            ],
          ],
          if (showPreview &&
              !(_direct &&
                  state.preview?.operation !=
                      ProgressLocalOperation.phaseDelete &&
                  !(_editClearWeight || _editClearWaist)) &&
              !(widget.onDeletePhase != null &&
                  state.preview?.operation ==
                      ProgressLocalOperation.phaseDelete) &&
              !(widget.onDeleteMeasurement != null &&
                  state.preview?.operation ==
                      ProgressLocalOperation.metricDelete)) ...[
            const SizedBox(height: AppSpacing.md),
            _buildPreviewCard(
              context,
              observed,
              state,
              renderedTick,
              state.preview!,
            ),
          ],
          if (isEmpty && widget.section == null) ...[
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
                    'Chưa có số đo, giai đoạn hoặc ảnh trong khoảng này.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
          ],
          if (daily) ...[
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
            if ((!_direct || validEditingMetric == null) &&
                (state.canPrepare || (!isEmpty && widget.section == null))) ...[
              const SizedBox(height: AppSpacing.sm),
              if (!manualVisible)
                FilledButton.icon(
                  key: const Key('progress-add-measurement'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.of(context).primary,
                    foregroundColor: AppColors.of(context).onPrimary,
                    minimumSize: const Size(0, 52),
                  ),
                  onPressed: _isBusy
                      ? null
                      : () {
                          if (!_isRendered(observed, state, renderedTick)) {
                            return;
                          }
                          _openEntry(observed);
                        },
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Ghi số đo'),
                )
              else
                KeyedSubtree(
                  key: _createForm,
                  child: _buildMetricCreateFormCard(
                    context,
                    observed,
                    state,
                    renderedTick,
                  ),
                ),
            ],
            if (daily &&
                const bool.fromEnvironment('NOURA_M5_MODULE_TEXT') &&
                widget.serverConfirmationAvailable &&
                !_isBusy &&
                state.canPrepare &&
                state.preview == null &&
                !isConflict &&
                validEditingMetric == null &&
                validRestoringMetric == null &&
                today != null)
              MeasurementSentencePanel(
                key: ObjectKey(snapshot),
                today: today,
                fill: (input) {
                  final day = observed.measurementToday;
                  if (!mounted ||
                      !widget.serverConfirmationAvailable ||
                      _isBusy ||
                      !_isRendered(observed, state, renderedTick) ||
                      day == null ||
                      input.day.compareTo(day) > 0) {
                    return 'Hãy tải lại để kiểm tra ngày đo. Chưa lưu số đo.';
                  }
                  if (!snapshot.range.contains(input.day)) {
                    return 'Ngày đo nằm ngoài khoảng đang xem.';
                  }
                  if (_createMetricDateController.text.isNotEmpty ||
                      _createMetricWeightController.text.isNotEmpty ||
                      _createMetricWaistController.text.isNotEmpty ||
                      _editingMetricDate != null ||
                      _restoringMetricDate != null) {
                    return 'Bạn đang nhập số đo. Hãy hoàn tất hoặc xóa các ô đã nhập trước.';
                  }
                  final previous = snapshot.metricOn(input.day);
                  final weight = input.kind == ProgressMetricKind.weight;
                  if (previous != null &&
                      !previous.deleted &&
                      (weight ? previous.weight : previous.waist) ==
                          input.value) {
                    return 'Bạn đã ghi số đo này cho ngày đã chọn.';
                  }
                  final value = input.value.decimal.replaceAll('.', ',');
                  if (previous != null && !previous.deleted) {
                    _handleStartEditMetric(
                      observed,
                      state,
                      renderedTick,
                      previous,
                      prefill: false,
                    );
                    (weight
                                ? _editMetricWeightController
                                : _editMetricWaistController)
                            .text =
                        value;
                  } else {
                    setState(() => _creating = true);
                    _createMetricDateController.text = input.day.displayDay;
                    (weight
                                ? _createMetricWeightController
                                : _createMetricWaistController)
                            .text =
                        value;
                    _show(_createForm);
                  }
                  return null;
                },
              ),
            if (!isEmpty &&
                (widget.section == null || liveMetrics.isNotEmpty)) ...[
              const SizedBox(height: AppSpacing.md),
              if (widget.section != null)
                ExpansionTile(
                  key: ObjectKey(liveMetrics.first),
                  shape: const Border(),
                  collapsedShape: const Border(),
                  title: const Text('Lịch sử số đo'),
                  leading: const Icon(Icons.history_rounded),
                  subtitle: liveMetrics.length > 5
                      ? Text('${liveMetrics.length} ngày · Cuộn để xem thêm')
                      : null,
                  children: [
                    _HistoryList(
                      key: const Key('progress-measurement-history'),
                      rowCount: liveMetrics.length,
                      itemBuilder: (context, index) => _buildMetricRow(
                        context,
                        observed,
                        state,
                        renderedTick,
                        liveMetrics[index],
                      ),
                    ),
                  ],
                )
              else
                _buildMetricsListCard(
                  context,
                  observed,
                  state,
                  renderedTick,
                  liveMetrics,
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
          ],
          if (phases) ...[
            if (_direct &&
                state.canPrepare &&
                livePhases.isNotEmpty &&
                editingPhase == null &&
                state.selectedPhaseId == null)
              OutlinedButton.icon(
                onPressed: _isBusy || _lockedForSave
                    ? null
                    : () => _show(_newPhase),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Thêm giai đoạn'),
              ),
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
            if (!isEmpty || widget.section != null) ...[
              const SizedBox(height: AppSpacing.md),
              _buildPhaseListCard(
                context,
                observed,
                state,
                renderedTick,
                livePhases,
              ),
            ],
            if ((!_direct ||
                    (editingPhase == null && state.selectedPhaseId == null)) &&
                (state.canPrepare || (!isEmpty && widget.section == null))) ...[
              const SizedBox(height: AppSpacing.md),
              KeyedSubtree(
                key: _newPhase,
                child: _buildPhaseCreateFormCard(
                  context,
                  observed,
                  state,
                  renderedTick,
                ),
              ),
            ],
          ],
          if (widget.section == null && !isEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            _buildCompareSectionCard(
              context,
              observed,
              state,
              renderedTick,
              visiblePhotos,
            ),
          ],
        ],
      ),
    );
  }

  Widget _reloadButton(
    ProgressController observed,
    ProgressViewState state,
    int renderedTick,
  ) => NouraOutlinedButton(
    key: ProgressLocalPanel.reloadButtonKey,
    label: 'Tải lại',
    leadingIcon: Icons.refresh_rounded,
    isLoading: _isReloading,
    onPressed: _isBusy || _lockedForSave
        ? null
        : () => _handleReload(observed, state, renderedTick),
  );

  Widget _buildHeaderCard(
    BuildContext context,
    ProgressController observed,
    ProgressViewState state,
    int renderedTick, {
    required bool showRefresh,
  }) {
    final textTheme = Theme.of(context).textTheme;
    final selectedPhase = state.snapshot?.phases
        .where(
          (phase) =>
              !phase.deleted &&
              phase.id == state.selectedPhaseId &&
              phase.version == state.selectedPhaseVersion,
        )
        .firstOrNull;
    if (widget.section != null) {
      return Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (selectedPhase != null &&
                    widget.section != ProgressSection.phases)
                  Text(selectedPhase.name, style: textTheme.titleMedium),
                if (selectedPhase == null ||
                    widget.section != ProgressSection.phases)
                  Text(
                    state.range.key == '1900-01-01/2100-12-31'
                        ? 'Toàn bộ thời gian'
                        : '${state.range.start.displayDay} – ${state.range.end.displayDay}',
                    style: textTheme.bodyMedium,
                  ),
                if (observed.hasRangeFilter || selectedPhase != null)
                  TextButton.icon(
                    key: const Key('progress-reset-range'),
                    icon: const Icon(Icons.date_range_rounded),
                    label: Text(
                      widget.section == ProgressSection.phases &&
                              selectedPhase != null
                          ? 'Tất cả giai đoạn'
                          : 'Bỏ lọc thời gian',
                    ),
                    onPressed: _isBusy || state.preview != null
                        ? null
                        : () => _handleReload(
                            observed,
                            state,
                            renderedTick,
                            resetRange: true,
                          ),
                  ),
              ],
            ),
          ),
          if (showRefresh)
            IconButton(
              key: ProgressLocalPanel.reloadButtonKey,
              tooltip: 'Tải lại',
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              icon: const Icon(Icons.refresh_rounded),
              onPressed: _isBusy || _lockedForSave
                  ? null
                  : () => _handleReload(observed, state, renderedTick),
            ),
        ],
      );
    }
    return NouraSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Khoảng thời gian đang xem', style: textTheme.titleLarge),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            '${state.range.start.displayDay} – ${state.range.end.displayDay}',
            style: textTheme.bodyMedium,
          ),
          if (selectedPhase != null) ...[
            const SizedBox(height: AppSpacing.xxs),
            Text(
              'Giai đoạn đang chọn · ${selectedPhase.name}',
              style: textTheme.bodySmall,
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          _reloadButton(observed, state, renderedTick),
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
    return KeyedSubtree(
      key: _preview,
      child: NouraSurface(
        key: ProgressLocalPanel.previewSectionKey,
        color: AppColors.of(context).surfaceElevated,
        borderColor: AppColors.of(context).secondary,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              preview.operation == ProgressLocalOperation.metricRestore &&
                      widget.section == ProgressSection.daily
                  ? 'Ghi lại số đo cho ngày đã xóa'
                  : preview.title,
              key: ProgressLocalPanel.previewTitleKey,
              style: textTheme.titleMedium,
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              progressSummaryDisplay(preview.summary),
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
            if (widget.serverConfirmationAvailable &&
                widget.onShowConfirmation != null) ...[
              NouraPrimaryButton(
                key: const Key('progress-jump-confirmation'),
                label: 'Đến bước xác nhận',
                leadingIcon: Icons.arrow_downward_rounded,
                onPressed: _isBusy ? null : widget.onShowConfirmation,
              ),
              const SizedBox(height: AppSpacing.xs),
            ],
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
    if (widget.section == ProgressSection.phases && livePhases.isNotEmpty) {
      final selected = livePhases
          .where(
            (p) =>
                p.id == state.selectedPhaseId &&
                p.version == state.selectedPhaseVersion &&
                p.range.key == state.range.key,
          )
          .firstOrNull;
      final available = !_isBusy && !_lockedForSave;
      final canWrite = available && state.canPrepare;
      final visible = selected == null ? livePhases : [selected];
      Widget card(ProgressGoalPhase phase) => Padding(
        key: selected == null ? null : _phaseDetail,
        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
        child: ProgressPhaseCard(
          key: ProgressLocalPanel.phaseRowKey(phase.id),
          phase: phase,
          today: observed.measurementToday,
          snapshot: state.snapshot!,
          detailed: selected != null,
          detailsKey: ProgressLocalPanel.phaseSelectButtonKey(phase.id),
          editKey: ProgressLocalPanel.phaseEditButtonKey(phase.id),
          deleteKey: ProgressLocalPanel.phaseDeleteButtonKey(phase.id),
          onDetails: !available
              ? null
              : () => _handleSelectPhase(observed, state, renderedTick, phase),
          onEdit: !canWrite
              ? null
              : () =>
                    _handleStartEditPhase(observed, state, renderedTick, phase),
          onDelete: !canWrite
              ? null
              : () => _handlePreparePhaseDelete(
                  observed,
                  state,
                  renderedTick,
                  phase,
                ),
          onReview: available ? widget.onReview : null,
          onCompare: !available || widget.onSelectSection == null
              ? null
              : () => widget.onSelectSection!(ProgressSection.comparison),
          onMeasure:
              !canWrite ||
                  widget.onSelectSection == null ||
                  _defaultDate(observed) == null
              ? null
              : () {
                  if (!_isRendered(observed, state, renderedTick)) return;
                  widget.onSelectSection!(ProgressSection.daily);
                  _openEntry(observed);
                },
        ),
      );
      if (visible.length > 5) {
        return _HistoryList(
          key: ProgressLocalPanel.phaseSectionKey,
          rowCount: visible.length,
          itemBuilder: (_, index) => card(visible[index]),
          maxHeight: 480,
        );
      }
      return Column(
        key: ProgressLocalPanel.phaseSectionKey,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [for (final phase in visible) card(phase)],
      );
    }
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
            ? AppColors.of(context).surfaceSelected
            : AppColors.of(context).surfaceElevated,
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(
          color: isSelected
              ? AppColors.of(context).primary
              : AppColors.of(context).divider,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(phase.name, style: textTheme.titleMedium),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            '${phase.range.start.displayDay} – ${phase.range.end.displayDay}'
            "${widget.section == null ? ' · v${phase.version}' : ''}",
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
                onPressed: !_isBusy && !_lockedForSave && state.canPrepare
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
                onPressed: !_isBusy && !_lockedForSave && state.canPrepare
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
          Text('Lịch sử số đo', style: textTheme.titleLarge),
          const SizedBox(height: AppSpacing.sm),
          if (liveMetrics.isEmpty)
            Text(
              'Bạn chưa ghi cân nặng hoặc vòng eo trong khoảng này.',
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
        : '${metric.weight!.decimal.replaceAll('.', ',')} kg';
    final waistDisplay = metric.waist == null
        ? 'Chưa có'
        : '${metric.waist!.decimal.replaceAll('.', ',')} cm';

    final VoidCallback? edit = !_isBusy && !_lockedForSave && state.canPrepare
        ? () => _handleStartEditMetric(observed, state, renderedTick, metric)
        : null;
    final VoidCallback? remove =
        !_isBusy &&
            state.canPrepare &&
            (widget.onDeleteMeasurement == null ||
                (widget.serverConfirmationAvailable && state.preview == null))
        ? () =>
              _handlePrepareMetricDelete(observed, state, renderedTick, metric)
        : null;
    if (widget.section != null) {
      final values = [
        if (metric.weight != null) weightDisplay,
        if (metric.waist != null) waistDisplay,
      ];
      return Container(
        key: ProgressLocalPanel.metricRowKey(metric.id),
        constraints: const BoxConstraints(minHeight: _historyRowHeight),
        padding: const EdgeInsets.symmetric(vertical: 6),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: AppColors.of(context).divider),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(metric.date.displayDay, style: textTheme.titleSmall),
                  Text(values.join(' · '), style: textTheme.bodyMedium),
                ],
              ),
            ),
            IconButton(
              key: ProgressLocalPanel.metricEditButtonKey(metric.id),
              tooltip: 'Sửa số đo',
              icon: const Icon(Icons.edit_outlined),
              onPressed: edit,
            ),
            IconButton(
              key: ProgressLocalPanel.metricDeleteButtonKey(metric.id),
              tooltip: 'Xóa số đo',
              color: AppColors.of(context).error,
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: remove,
            ),
          ],
        ),
      );
    }
    return Container(
      key: ProgressLocalPanel.metricRowKey(metric.id),
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.of(context).surfaceElevated,
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(color: AppColors.of(context).divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${metric.date.displayDay} · v${metric.version}',
            style: textTheme.titleMedium,
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            'Cân nặng: $weightDisplay · Vòng eo: $waistDisplay',
            style: textTheme.bodyMedium,
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            'Múi giờ · ${progressTimezoneDisplay(metric.timezoneSnapshot)}',
            style: textTheme.bodySmall,
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              _ActionChipButton(
                key: ProgressLocalPanel.metricEditButtonKey(metric.id),
                label: 'Sửa số đo',
                onPressed: edit,
              ),
              _ActionChipButton(
                key: ProgressLocalPanel.metricDeleteButtonKey(metric.id),
                label: 'Xóa số đo',
                destructive: true,
                onPressed: remove,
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
          Text('Số đo đã xóa', style: textTheme.titleMedium),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            'Chọn ngày cần khôi phục rồi nhập lại số đo.',
            style: textTheme.bodySmall,
          ),
          const SizedBox(height: AppSpacing.sm),
          for (final (index, row) in tombstones.indexed) ...[
            if (index > 0) const SizedBox(height: AppSpacing.xs),
            Container(
              key: ProgressLocalPanel.tombstoneRowKey(row.id),
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: AppColors.of(context).background,
                borderRadius: BorderRadius.circular(AppRadii.control),
                border: Border.all(color: AppColors.of(context).divider),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${row.date.displayDay} · Đã xóa',
                    style: textTheme.bodyMedium,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  _ActionChipButton(
                    key: ProgressLocalPanel.tombstoneRestoreButtonKey(row.id),
                    label: 'Khôi phục ngày này',
                    onPressed: !_isBusy && !_lockedForSave && state.canPrepare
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

  Widget _compareReadings(
    BuildContext context,
    ProgressSnapshot snapshot,
    ProgressDate first,
    ProgressDate last,
  ) {
    final theme = Theme.of(context).textTheme;
    Widget reading(String label, ProgressDate day) {
      final metric = snapshot.metricOn(day);
      final available = metric != null && !metric.deleted;
      final weight = available ? metric.weight : null;
      final waist = available ? metric.waist : null;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              color: day == first
                  ? AppColors.of(context).lilac
                  : AppColors.of(context).mint,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Text(
                label,
                style: theme.labelMedium?.copyWith(
                  color: AppColors.of(context).onAccent,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(day.displayDay, style: theme.titleSmall),
          const SizedBox(height: 6),
          Text(
            weight == null
                ? 'Chưa ghi cân nặng'
                : '${weight.decimal.replaceAll('.', ',')} kg',
            style: theme.bodyLarge,
          ),
          Text(
            waist == null
                ? 'Chưa ghi vòng eo'
                : '${waist.decimal.replaceAll('.', ',')} cm',
            style: theme.bodyLarge,
          ),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, box) {
        final narrow =
            box.maxWidth < 242 ||
            MediaQuery.textScalerOf(context).scale(14) > 19;
        return Column(
          children: [
            if (narrow)
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  reading('Trước', first),
                  const Divider(),
                  reading('Sau', last),
                ],
              )
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: reading('Trước', first)),
                  const SizedBox(width: 10),
                  Expanded(child: reading('Sau', last)),
                ],
              ),
            const Divider(height: 24),
          ],
        );
      },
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
    final days = [
      for (final row in state.snapshot!.metrics)
        if (!row.deleted) row.date,
    ]..sort();
    final canComparePhotos =
        !_isBusy && _selectedFirstPhoto != null && _selectedSecondPhoto != null;

    Widget metadata() => Column(
      key: ProgressLocalPanel.photoSectionKey,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          widget.section == null
              ? 'Chọn hai mốc ảnh'
              : 'Xem số đo theo ngày lưu ảnh',
          style: textTheme.titleMedium,
        ),
        const SizedBox(height: AppSpacing.xs),
        NouraInlineMessage(
          key: ProgressLocalPanel.photoLabelKey,
          tone: NouraMessageTone.information,
          message: state.photoPair.length == 2
              ? 'Đã chọn hai mốc. Tại đây chỉ hiển thị ngày và trạng thái ảnh.'
              : widget.section == null
              ? 'Chọn ảnh của hai ngày khác nhau.'
              : 'Chọn hai ngày có ảnh. Để xem hình, mở mục Ảnh.',
        ),
        const SizedBox(height: AppSpacing.sm),
        if (state.photoPair.isNotEmpty) ...[
          Container(
            key: ProgressLocalPanel.photoPairResultKey,
            padding: const EdgeInsets.all(AppSpacing.sm),
            decoration: BoxDecoration(
              color: AppColors.of(context).surfaceSelected,
              borderRadius: BorderRadius.circular(AppRadii.control),
              border: Border.all(color: AppColors.of(context).primary),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Hai ảnh đã chọn', style: textTheme.labelLarge),
                const SizedBox(height: AppSpacing.xxs),
                for (final photo in state.photoPair)
                  Text(
                    '${photo.date.displayDay} · '
                    '${_photoStateLabel(photo)}',
                    style: textTheme.bodySmall,
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (visiblePhotos.isEmpty)
          Text(
            'Chưa có thông tin ảnh trong khoảng này.',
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
            label: widget.section == null
                ? 'So sánh hai mốc ảnh đã chọn'
                : 'Đối chiếu số đo hai ngày này',
            onPressed: canComparePhotos
                ? () => _handleComparePhotos(observed, state, renderedTick)
                : null,
          ),
        ],
      ],
    );
    return NouraSurface(
      key: ProgressLocalPanel.compareSectionKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.section != ProgressSection.photos) ...[
            Text('So sánh hai mốc', style: textTheme.titleLarge),
            if (widget.section != null && days.length >= 2)
              TextButton.icon(
                key: const Key('progress-compare-extremes'),
                icon: const Icon(Icons.date_range_rounded),
                label: Text(
                  'Từ ${days.first.displayDay} đến ${days.last.displayDay}',
                ),
                onPressed: _isBusy
                    ? null
                    : () {
                        if (!_isRendered(observed, state, renderedTick)) return;
                        _compareFirstController.text = days.first.displayDay;
                        _compareSecondController.text = days.last.displayDay;
                        _handleCompareDateText(observed, state, renderedTick);
                      },
              )
            else if (widget.section != null)
              const Text('Cần số đo ở hai ngày khác nhau.'),

            const SizedBox(height: AppSpacing.sm),
            _calendarField(
              observed,
              state,
              renderedTick,
              ProgressLocalPanel.compareFirstDateFieldKey,
              _compareFirstController,
              'Ngày đầu',
              'Chọn ngày đầu',
              !_isBusy,
              TextInputAction.next,
            ),
            const SizedBox(height: AppSpacing.sm),
            _calendarField(
              observed,
              state,
              renderedTick,
              ProgressLocalPanel.compareSecondDateFieldKey,
              _compareSecondController,
              'Ngày cuối',
              'Chọn ngày cuối',
              !_isBusy,
              TextInputAction.done,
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
                  color: AppColors.of(context).surfaceElevated,
                  borderRadius: BorderRadius.circular(AppRadii.control),
                  border: Border.all(color: AppColors.of(context).divider),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.section == ProgressSection.comparison)
                      _compareReadings(
                        context,
                        state.snapshot!,
                        comparison.start,
                        comparison.end,
                      )
                    else
                      Text(
                        'Kết quả: ${comparison.start.displayDay} → '
                        '${comparison.end.displayDay}',
                        style: textTheme.labelLarge,
                      ),
                    const SizedBox(height: AppSpacing.xs),
                    if (widget.section == ProgressSection.comparison)
                      Text('Thay đổi cân nặng', style: textTheme.labelMedium),
                    Text(
                      comparison.weightLabel.replaceAll('.', ','),
                      key: ProgressLocalPanel.comparisonWeightLabelKey,
                      style: textTheme.bodyLarge,
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    if (widget.section == ProgressSection.comparison)
                      Text('Thay đổi vòng eo', style: textTheme.labelMedium),
                    Text(
                      comparison.waistLabel.replaceAll('.', ','),
                      key: ProgressLocalPanel.comparisonWaistLabelKey,
                      style: textTheme.bodyLarge,
                    ),
                  ],
                ),
              ),
            ],
          ],
          if (widget.section == null) const Divider(height: 32),

          if (widget.section == null)
            metadata()
          else if (widget.section == ProgressSection.photos)
            ExpansionTile(
              key: const Key('progress-photo-history'),
              title: Text('${visiblePhotos.length} ảnh trong khoảng này'),
              subtitle: const Text('Xem ngày và trạng thái'),
              leading: const Icon(Icons.collections_outlined),
              tilePadding: EdgeInsets.zero,
              children: [
                for (final photo in visiblePhotos)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '${photo.date.displayDay} · ${_photoStateLabel(photo)}',
                      ),
                    ),
                  ),
              ],
            )
          else if (visiblePhotos.isNotEmpty)
            ExpansionTile(
              key: const Key('progress-use-photo-dates'),
              title: const Text('Chọn ngày theo ảnh'),
              leading: const Icon(Icons.calendar_month_outlined),
              tilePadding: EdgeInsets.zero,
              children: [metadata()],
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
    final unavailable = _isBusy || observed.photoTemporarilyHidden(photo);
    final isFirst = _selectedFirstPhoto?.id == photo.id;
    final isSecond = _selectedSecondPhoto?.id == photo.id;

    return Container(
      key: ProgressLocalPanel.photoRowKey(photo.id),
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: isFirst || isSecond
            ? AppColors.of(context).surfaceSelected
            : AppColors.of(context).surfaceElevated,
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(
          color: isFirst || isSecond
              ? AppColors.of(context).primary
              : AppColors.of(context).divider,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${photo.date.displayDay} · ${_photoStateLabel(photo)}',
            style: textTheme.bodyLarge,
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
                onPressed: unavailable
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
                onPressed: unavailable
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
    final enabled = !_isBusy && !_lockedForSave && state.canPrepare;
    return NouraSurface(
      key: ProgressLocalPanel.phaseCreateFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Thêm giai đoạn mục tiêu', style: textTheme.titleMedium),
          const SizedBox(height: AppSpacing.sm),
          const ProgressDayLabel('Ngày bắt đầu'),
          TextField(
            minLines: 1,
            maxLines: null,
            key: ProgressLocalPanel.phaseCreateStartFieldKey,
            controller: _createPhaseStartController,
            enabled: enabled,
            keyboardType: TextInputType.none,
            showCursor: false,
            onTap: () async {
              final day = await pickJournalDay(
                context,
                'Ngày bắt đầu',
                _createPhaseStartController.text,
              );
              if (day != null &&
                  mounted &&
                  _isRendered(observed, state, renderedTick)) {
                _createPhaseStartController.text = _direct
                    ? day.split('-').reversed.join('/')
                    : day;
              }
            },
            decoration: const InputDecoration(
              hintMaxLines: 3,
              suffixIcon: Icon(Icons.calendar_month_outlined),
              hintText: 'Chọn ngày',
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          const ProgressDayLabel('Ngày kết thúc'),
          TextField(
            minLines: 1,
            maxLines: null,
            key: ProgressLocalPanel.phaseCreateEndFieldKey,
            controller: _createPhaseEndController,
            enabled: enabled,
            keyboardType: TextInputType.none,
            showCursor: false,
            onTap: () async {
              final day = await pickJournalDay(
                context,
                'Ngày kết thúc',
                _createPhaseEndController.text,
              );
              if (day != null &&
                  mounted &&
                  _isRendered(observed, state, renderedTick)) {
                _createPhaseEndController.text = _direct
                    ? day.split('-').reversed.join('/')
                    : day;
              }
            },
            decoration: const InputDecoration(
              hintMaxLines: 3,
              suffixIcon: Icon(Icons.calendar_month_outlined),
              hintText: 'Chọn ngày',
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
              helperMaxLines: 4,
              helperText: 'Để trống nếu không cần ghi chú.',
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          ..._inlineError(state, ProgressLocalPanel.phaseCreateFormKey),
          NouraPrimaryButton(
            key: ProgressLocalPanel.phaseCreateSubmitKey,
            label: _direct ? 'Tạo giai đoạn' : 'Xem trước giai đoạn',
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
    final enabled = !_isBusy && !_lockedForSave && state.canPrepare;
    return KeyedSubtree(
      key: _editPhaseForm,
      child: NouraSurface(
        key: ProgressLocalPanel.phaseEditFormKey,
        borderColor: AppColors.of(context).primary,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Sửa giai đoạn · ${phase.name}', style: textTheme.titleMedium),
            const SizedBox(height: AppSpacing.sm),
            const ProgressDayLabel('Ngày bắt đầu mới'),
            TextField(
              minLines: 1,
              maxLines: null,
              key: ProgressLocalPanel.phaseEditStartFieldKey,
              controller: _editPhaseStartController,
              enabled: enabled,
              keyboardType: TextInputType.none,
              showCursor: false,
              onTap: () async {
                final day = await pickJournalDay(
                  context,
                  'Ngày bắt đầu mới',
                  _editPhaseStartController.text,
                );
                if (day != null &&
                    mounted &&
                    _isRendered(observed, state, renderedTick)) {
                  _editPhaseStartController.text = _direct
                      ? day.split('-').reversed.join('/')
                      : day;
                }
              },
              decoration: const InputDecoration(
                hintMaxLines: 3,
                suffixIcon: Icon(Icons.calendar_month_outlined),
                hintText: 'Chọn ngày',
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            const ProgressDayLabel('Ngày kết thúc mới'),
            TextField(
              minLines: 1,
              maxLines: null,
              key: ProgressLocalPanel.phaseEditEndFieldKey,
              controller: _editPhaseEndController,
              enabled: enabled,
              keyboardType: TextInputType.none,
              showCursor: false,
              onTap: () async {
                final day = await pickJournalDay(
                  context,
                  'Ngày kết thúc mới',
                  _editPhaseEndController.text,
                );
                if (day != null &&
                    mounted &&
                    _isRendered(observed, state, renderedTick)) {
                  _editPhaseEndController.text = _direct
                      ? day.split('-').reversed.join('/')
                      : day;
                }
              },
              decoration: const InputDecoration(
                hintMaxLines: 3,
                suffixIcon: Icon(Icons.calendar_month_outlined),
                hintText: 'Chọn ngày',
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
            ..._inlineError(state, ProgressLocalPanel.phaseEditFormKey),
            NouraPrimaryButton(
              key: ProgressLocalPanel.phaseEditSubmitKey,
              label: _direct ? 'Lưu thay đổi' : 'Xem trước sửa giai đoạn',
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
              onPressed: _isBusy || _lockedForSave
                  ? null
                  : () {
                      if (!_isRendered(observed, state, renderedTick)) return;
                      setState(_clearEditPhaseState);
                    },
            ),
          ],
        ),
      ),
    );
  }

  Widget _calendarField(
    ProgressController observed,
    ProgressViewState state,
    int renderedTick,
    Key key,
    TextEditingController field,
    String label,
    String pickerLabel,
    bool enabled,
    TextInputAction action,
  ) {
    Future<void> choose() async {
      final day = await pickJournalDay(
        context,
        pickerLabel,
        field.text.isEmpty &&
                _direct &&
                key == ProgressLocalPanel.metricCreateDateFieldKey
            ? _defaultDate(observed)?.value ?? ''
            : field.text,
        localized: true,
      );
      if (day != null &&
          mounted &&
          _isRendered(observed, state, renderedTick)) {
        if (_direct && key == ProgressLocalPanel.metricCreateDateFieldKey) {
          if (_entryDate(observed) == _calendarInput(day)) return;
          final existing = _existing(observed);
          final changed =
              _createMetricWeightController.text !=
                  (existing?.weight?.decimal.replaceAll('.', ',') ?? '') ||
              _createMetricWaistController.text !=
                  (existing?.waist?.decimal.replaceAll('.', ',') ?? '');
          if (changed) {
            final discard = await showDialog<bool>(
              context: context,
              builder: (context) => AlertDialog(
                title: const Text('Đổi ngày ghi số đo?'),
                content: const Text(
                  'Các số vừa nhập chưa được lưu. Đổi ngày sẽ bỏ các thay đổi này.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Giữ lại'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Đổi ngày'),
                  ),
                ],
              ),
            );
            if (discard != true ||
                !_isRendered(observed, state, renderedTick)) {
              return;
            }
          }
          setState(() {
            field.text = day;
            _fillExisting(observed);
          });
        } else {
          field.text = day;
        }
      }
    }

    final defaultDay =
        _direct && key == ProgressLocalPanel.metricCreateDateFieldKey
        ? _defaultDate(observed)
        : null;
    final hint = defaultDay == null
        ? (_direct ? 'Chọn ngày' : 'Ngày/tháng/năm')
        : defaultDay == observed.measurementToday
        ? 'Hôm nay · ${defaultDay.displayDay}'
        : defaultDay.displayDay;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ProgressDayLabel(label),
        TextField(
          key: key,
          controller: field,
          enabled: enabled,
          minLines: 1,
          maxLines: null,
          textInputAction: action,
          keyboardType: TextInputType.none,
          showCursor: false,
          onTap: choose,
          decoration: InputDecoration(
            hintText: hint,
            hintMaxLines: 4,
            suffixIcon: IconButton(
              tooltip: pickerLabel,
              icon: const Icon(Icons.calendar_month_outlined),
              onPressed: enabled ? choose : null,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMetricCreateFormCard(
    BuildContext context,
    ProgressController observed,
    ProgressViewState state,
    int renderedTick,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final enabled = !_isBusy && !_lockedForSave && state.canPrepare;
    final existing = _existing(observed);
    return NouraSurface(
      key: ProgressLocalPanel.metricCreateFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  existing == null
                      ? 'Ghi số đo mới'
                      : 'Sửa số đo ngày ${existing.date.displayDay}',
                  style: textTheme.titleLarge,
                ),
              ),
              if (_creating && !_lockedForSave)
                IconButton(
                  tooltip: 'Thu gọn biểu mẫu',
                  icon: const Icon(Icons.keyboard_arrow_up_rounded),
                  onPressed: () {
                    FocusScope.of(context).unfocus();
                    setState(() => _creating = false);
                  },
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            existing == null
                ? 'Điền một hoặc cả hai.'
                : 'Để trống một ô để giữ số đo cũ.',
            style: textTheme.bodySmall,
          ),
          const SizedBox(height: AppSpacing.sm),
          _calendarField(
            observed,
            state,
            renderedTick,
            ProgressLocalPanel.metricCreateDateFieldKey,
            _createMetricDateController,
            'Ngày ghi nhận',
            'Chọn ngày ghi số đo',
            enabled,
            TextInputAction.done,
          ),

          const SizedBox(height: AppSpacing.sm),
          LayoutBuilder(
            builder: (context, constraints) {
              final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
              final weightField = TextField(
                key: ProgressLocalPanel.metricCreateWeightFieldKey,
                controller: _createMetricWeightController,
                textInputAction: TextInputAction.next,
                enabled: enabled,
                keyboardType: TextInputType.none,
                showCursor: false,
                onTap: () async {
                  final picked = await pickBodyValue(
                    context,
                    label: 'Cân nặng',
                    unit: 'kg',
                    value: _createMetricWeightController.text,
                    seedHundredths: 7000,
                    minHundredths: 1,
                    maxHundredths: 100000,
                  );
                  if (picked != null &&
                      mounted &&
                      _isRendered(observed, state, renderedTick)) {
                    _createMetricWeightController.text = picked;
                  }
                },
                decoration: const InputDecoration(
                  suffixIcon: Icon(Icons.unfold_more_rounded),
                  labelText: 'Cân nặng',
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                  suffixText: 'kg',
                  hintText: '70,50',
                ),
              );
              final waistField = TextField(
                key: ProgressLocalPanel.metricCreateWaistFieldKey,
                controller: _createMetricWaistController,
                textInputAction: TextInputAction.next,
                enabled: enabled,
                keyboardType: TextInputType.none,
                showCursor: false,
                onTap: () async {
                  final picked = await pickBodyValue(
                    context,
                    label: 'Vòng eo',
                    unit: 'cm',
                    value: _createMetricWaistController.text,
                    seedHundredths: 8000,
                    minHundredths: 1,
                    maxHundredths: 100000,
                  );
                  if (picked != null &&
                      mounted &&
                      _isRendered(observed, state, renderedTick)) {
                    _createMetricWaistController.text = picked;
                  }
                },
                decoration: const InputDecoration(
                  suffixIcon: Icon(Icons.unfold_more_rounded),
                  labelText: 'Vòng eo',
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                  suffixText: 'cm',
                  hintText: '79,50',
                ),
              );
              // Two fields need space for the number, permanent unit and picker affordance.
              final minFieldWidth = 84 + 112 * textScale;
              if (constraints.maxWidth < minFieldWidth * 2 + AppSpacing.sm ||
                  textScale >= 1.35) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    weightField,
                    const SizedBox(height: AppSpacing.sm),
                    waistField,
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: weightField),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(child: waistField),
                ],
              );
            },
          ),
          const SizedBox(height: AppSpacing.sm),
          const SizedBox(height: AppSpacing.md),
          ..._inlineError(state, ProgressLocalPanel.metricCreateFormKey),
          NouraPrimaryButton(
            key: ProgressLocalPanel.metricCreateSubmitKey,
            label: _direct
                ? existing == null
                      ? 'Lưu'
                      : 'Lưu thay đổi'
                : 'Xem trước số đo',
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
    final enabled = !_isBusy && !_lockedForSave && state.canPrepare;
    final currentWeight = row.weight == null
        ? 'Chưa có'
        : '${row.weight!.decimal.replaceAll('.', ',')} kg';
    final currentWaist = row.waist == null
        ? 'Chưa có'
        : '${row.waist!.decimal.replaceAll('.', ',')} cm';

    return KeyedSubtree(
      key: _editMetricForm,
      child: NouraSurface(
        key: ProgressLocalPanel.metricEditFormKey,
        borderColor: AppColors.of(context).primary,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Sửa số đo ngày ${row.date.displayDay}',
              style: textTheme.titleMedium,
            ),
            const SizedBox(height: AppSpacing.xxs),
            Text(
              'Chỉ nhập số đo muốn thay đổi. Để trống ô còn lại để giữ số cũ.',
              style: textTheme.bodySmall,
            ),
            const SizedBox(height: AppSpacing.sm),
            TextField(
              key: ProgressLocalPanel.metricEditWeightFieldKey,
              controller: _editMetricWeightController,
              enabled: enabled && !_editClearWeight,
              keyboardType: TextInputType.none,
              showCursor: false,
              onTap: () async {
                final picked = await pickBodyValue(
                  context,
                  label: 'Cân nặng',
                  unit: 'kg',
                  value: _editMetricWeightController.text,
                  seedHundredths: 7000,
                  minHundredths: 1,
                  maxHundredths: 100000,
                );
                if (picked != null &&
                    mounted &&
                    _isRendered(observed, state, renderedTick)) {
                  _editMetricWeightController.text = picked;
                }
              },
              decoration: InputDecoration(
                suffixIcon: Icon(Icons.unfold_more_rounded),
                labelText: 'Cân nặng mới',
                floatingLabelBehavior: FloatingLabelBehavior.always,
                suffixText: 'kg',
                hintText: '71,25',
                helperMaxLines: 4,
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
              keyboardType: TextInputType.none,
              showCursor: false,
              onTap: () async {
                final picked = await pickBodyValue(
                  context,
                  label: 'Vòng eo',
                  unit: 'cm',
                  value: _editMetricWaistController.text,
                  seedHundredths: 8000,
                  minHundredths: 1,
                  maxHundredths: 100000,
                );
                if (picked != null &&
                    mounted &&
                    _isRendered(observed, state, renderedTick)) {
                  _editMetricWaistController.text = picked;
                }
              },
              decoration: InputDecoration(
                suffixIcon: Icon(Icons.unfold_more_rounded),
                labelText: 'Vòng eo mới',
                floatingLabelBehavior: FloatingLabelBehavior.always,
                suffixText: 'cm',
                hintText: '78,50',
                helperMaxLines: 4,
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
            ..._inlineError(state, ProgressLocalPanel.metricEditFormKey),
            NouraPrimaryButton(
              key: ProgressLocalPanel.metricEditSubmitKey,
              label: _direct && !_editClearWeight && !_editClearWaist
                  ? 'Lưu thay đổi'
                  : 'Xem trước thay đổi',
              onPressed: enabled
                  ? () =>
                        _handlePrepareMetricEdit(observed, state, renderedTick)
                  : null,
            ),
            const SizedBox(height: AppSpacing.xs),
            NouraOutlinedButton(
              key: ProgressLocalPanel.metricEditCancelKey,
              label: 'Đóng chỉnh sửa',
              onPressed: _isBusy || _lockedForSave
                  ? null
                  : () {
                      if (!_isRendered(observed, state, renderedTick)) return;
                      setState(_clearEditMetricState);
                    },
            ),
          ],
        ),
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
    final enabled = !_isBusy && !_lockedForSave && state.canPrepare;
    return KeyedSubtree(
      key: _restoreForm,
      child: NouraSurface(
        key: ProgressLocalPanel.metricRestoreFormKey,
        borderColor: AppColors.of(context).secondary,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Khôi phục số đo ngày ${tombstone.date.displayDay}',
              style: textTheme.titleMedium,
            ),
            const SizedBox(height: AppSpacing.xxs),
            Text(
              'Nhập ít nhất một số đo để khôi phục bản ghi đã xóa. $_decimalHelp',
              style: textTheme.bodySmall,
            ),
            const SizedBox(height: AppSpacing.sm),
            TextField(
              key: ProgressLocalPanel.metricRestoreWeightFieldKey,
              controller: _restoreMetricWeightController,
              enabled: enabled,
              keyboardType: TextInputType.none,
              showCursor: false,
              onTap: () async {
                final picked = await pickBodyValue(
                  context,
                  label: 'Cân nặng',
                  unit: 'kg',
                  value: _restoreMetricWeightController.text,
                  seedHundredths: 7000,
                  minHundredths: 1,
                  maxHundredths: 100000,
                );
                if (picked != null &&
                    mounted &&
                    _isRendered(observed, state, renderedTick)) {
                  _restoreMetricWeightController.text = picked;
                }
              },
              decoration: const InputDecoration(
                suffixIcon: Icon(Icons.unfold_more_rounded),
                labelText: 'Cân nặng',
                floatingLabelBehavior: FloatingLabelBehavior.always,
                suffixText: 'kg',
                hintText: '70,50',
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            TextField(
              key: ProgressLocalPanel.metricRestoreWaistFieldKey,
              controller: _restoreMetricWaistController,
              enabled: enabled,
              keyboardType: TextInputType.none,
              showCursor: false,
              onTap: () async {
                final picked = await pickBodyValue(
                  context,
                  label: 'Vòng eo',
                  unit: 'cm',
                  value: _restoreMetricWaistController.text,
                  seedHundredths: 8000,
                  minHundredths: 1,
                  maxHundredths: 100000,
                );
                if (picked != null &&
                    mounted &&
                    _isRendered(observed, state, renderedTick)) {
                  _restoreMetricWaistController.text = picked;
                }
              },
              decoration: const InputDecoration(
                suffixIcon: Icon(Icons.unfold_more_rounded),
                labelText: 'Vòng eo',
                floatingLabelBehavior: FloatingLabelBehavior.always,
                suffixText: 'cm',
                hintText: '79,50',
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            NouraPrimaryButton(
              key: ProgressLocalPanel.metricRestoreSubmitKey,
              label: 'Xem trước khôi phục chỉ số',
              onPressed: enabled
                  ? () => _handlePrepareMetricRestore(
                      observed,
                      state,
                      renderedTick,
                    )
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
      ),
    );
  }
}

const _historyRowHeight = 76.0;

class _HistoryList extends StatelessWidget {
  const _HistoryList({
    required this.rowCount,
    required this.itemBuilder,
    this.maxHeight = 5 * _historyRowHeight,
    super.key,
  });

  final int rowCount;
  final IndexedWidgetBuilder itemBuilder;
  final double maxHeight;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(maxHeight: maxHeight),
    child: ListView.builder(
      padding: EdgeInsets.zero,
      primary: false,
      shrinkWrap: true,
      itemCount: rowCount,
      itemBuilder: itemBuilder,
    ),
  );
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
        ? AppColors.of(context).textDisabled
        : destructive
        ? AppColors.of(context).error
        : selected
        ? AppColors.of(context).onPrimary
        : AppColors.of(context).primary;
    final background = !enabled
        ? AppColors.of(context).background
        : selected
        ? AppColors.of(context).primary
        : AppColors.of(context).surfacePrimary;
    final borderColor = !enabled
        ? AppColors.of(context).divider
        : destructive
        ? AppColors.of(context).error
        : selected
        ? AppColors.of(context).primary
        : AppColors.of(context).borderStrong;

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
        ? AppColors.of(context).divider
        : checked
        ? AppColors.of(context).warning
        : AppColors.of(context).borderStrong;
    final bgColor = !enabled
        ? AppColors.of(context).background
        : checked
        ? AppColors.of(context).warning.withValues(alpha: 0.10)
        : AppColors.of(context).surfacePrimary;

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
                        ? AppColors.of(context).warning
                        : AppColors.of(context).textSecondary,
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
