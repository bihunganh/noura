import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../auth/domain/auth_models.dart';
import '../domain/workout.dart';
import 'workout_history_controller.dart';
import 'workout_draft_editor.dart';
import 'workout_catalog_option.dart';
import 'workout_session_controller.dart';
import 'workout_session_draft.dart';
import 'workout_set_input.dart';

enum WorkoutWorkspacePhase { locked, restoring, ready, unavailable }

enum WorkoutWorkspaceTab { history, editor }

final class WorkoutWorkspaceState {
  const WorkoutWorkspaceState({
    required this.phase,
    required this.tab,
    required this.editor,
    required this.history,
    required this.canNavigate,
    this.editorFields,
    this.actionMessage,
  });
  final WorkoutWorkspacePhase phase;
  final WorkoutWorkspaceTab tab;
  final WorkoutSessionState editor;
  final WorkoutHistoryState history;
  final bool canNavigate;
  final WorkoutEditorFields? editorFields;
  final String? actionMessage;
  bool get requiresDiscardConfirmation => editor.hasUnsavedChanges;
}

/// Composition boundary; owns both supplied controllers (but NOT their store).
/// The host must derive binding from its authenticated session, never UI input.
/// AuthSessionState is an additional profile gate, not a JWT/session verifier.
/// Production provider/route and SDK binding are deliberately not installed here.
final class WorkoutWorkspaceController extends ChangeNotifier {
  WorkoutWorkspaceController({
    required WorkoutSessionController editor,
    required this._history,
    this.refreshCalendar,
  }) : _editor = editor {
    if (!editor.requiresServerConfirmation) {
      throw ArgumentError('Workout workspace requires server confirmation.');
    }
    // Clear a reused controller before exposing any view, even if it had an owner.
    unawaited(_editor.activate(null));
    unawaited(_history.activate(null));
    _editor.addListener(_editorChanged);
    _history.addListener(_changed);
  }

  final WorkoutSessionController _editor;
  final WorkoutHistoryController _history;
  final Future<void> Function(WorkoutIdentity identity, String zone)?
  refreshCalendar;
  WorkoutIdentity? _identity;
  bool _binding = false, _historyActive = false, _disposed = false;
  int _epoch = 0;
  Future<void>? _bindingFuture;
  WorkoutEditorFields? _fields;
  bool _completeFields = false;
  String? _actionMessage;
  WorkoutDraftEditor get _draftEditor =>
      WorkoutDraftEditor(newId: _editor.newId);
  WorkoutWorkspaceTab _tab = WorkoutWorkspaceTab.history;
  static const _editable = {
    WorkoutSessionPhase.ready,
    WorkoutSessionPhase.preview,
    WorkoutSessionPhase.reviewing,
    WorkoutSessionPhase.invalid,
    WorkoutSessionPhase.failed,
    WorkoutSessionPhase.saved,
  };

  bool get _ready => !_disposed && !_binding && _identity != null;
  bool get _pending =>
      _editor.state.pending != null ||
      const {
        WorkoutSessionPhase.saving,
        WorkoutSessionPhase.ambiguous,
        WorkoutSessionPhase.queueFailed,
        WorkoutSessionPhase.cleanupFailed,
        WorkoutSessionPhase.legacyPending,
      }.contains(_editor.state.phase);
  bool get _canNavigate =>
      _ready && !_pending && _editable.contains(_editor.state.phase);
  bool get _canEdit => _canNavigate && _tab == WorkoutWorkspaceTab.editor;

  WorkoutWorkspaceState get state {
    // Never pair the new owner's auth state with the previous owner's child data.
    if (!_ready) {
      return WorkoutWorkspaceState(
        phase: !_disposed && _identity != null
            ? WorkoutWorkspacePhase.restoring
            : WorkoutWorkspacePhase.locked,
        tab: _tab,
        canNavigate: false,
        editor: const WorkoutSessionState(phase: WorkoutSessionPhase.locked),
        history: WorkoutHistoryState(
          phase: WorkoutHistoryPhase.locked,
          scope: _history.state.scope,
        ),
      );
    }
    return WorkoutWorkspaceState(
      phase: _editor.state.phase == WorkoutSessionPhase.unavailable
          ? WorkoutWorkspacePhase.unavailable
          : WorkoutWorkspacePhase.ready,
      tab: _tab,
      editor: _editor.state,
      history: _history.state,
      canNavigate: _canNavigate,
      editorFields: _fields,
      actionMessage: _actionMessage,
    );
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  void _editorChanged() {
    if (_disposed) return;
    _actionMessage = null;
    final draft = _editor.state.draft;
    _fields = draft == null
        ? null
        : WorkoutEditorFields(draft, requireComplete: _completeFields);
    if (_pending) {
      _tab = WorkoutWorkspaceTab.editor;
      if (_historyActive) {
        _historyActive = false;
        unawaited(_history.activate(null));
      }
    }
    _changed();
  }

  bool _current(int epoch, WorkoutIdentity identity) =>
      _ready && epoch == _epoch && identical(_identity, identity);

  /// Repeated profile notifications with the SAME binding object preserve edits.
  /// A new authenticated session must supply a new object, including A -> B -> A.
  Future<void> bindAuth(AuthSessionState auth, WorkoutIdentity? binding) {
    if (_disposed) return Future.value();
    final valid =
        auth.status == AuthStatus.signedInComplete &&
        binding != null &&
        auth.userId == binding.ownerId &&
        binding.ownerId.trim().isNotEmpty &&
        binding.ownerId == binding.ownerId.trim() &&
        binding.sessionKey.trim().isNotEmpty &&
        binding.sessionKey == binding.sessionKey.trim();
    final next = valid ? binding : null;
    if (next != null && identical(next, _identity)) {
      return _bindingFuture ?? Future.value();
    }
    final result = _bind(next);
    _bindingFuture = result;
    return result;
  }

  Future<void> _bind(WorkoutIdentity? identity) async {
    final epoch = ++_epoch;
    _binding = true;
    _fields = null;
    _completeFields = false;
    _actionMessage = null;
    _identity = identity;
    _historyActive = false;
    _tab = WorkoutWorkspaceTab.history;
    // Both calls synchronously clear visible data before either async restore.
    final restore = _editor.activate(identity);
    await _history.activate(null);
    await restore;
    if (_disposed || epoch != _epoch || !identical(_identity, identity)) return;
    _binding = false;
    if (identity != null && _pending) _tab = WorkoutWorkspaceTab.editor;
    _changed();
    if (identity != null && _canNavigate) await _refreshHistory();
  }

  Future<void> _refreshHistory() async {
    if (!_canNavigate) return;
    if (!_historyActive) {
      _historyActive = true;
      await _history.activate(_identity);
    } else {
      await _history.refresh();
    }
  }

  Future<bool> showHistory({bool discardUnsaved = false}) async {
    if (!_canNavigate || (_editor.state.hasUnsavedChanges && !discardUnsaved)) {
      return false;
    }
    final epoch = _epoch, identity = _identity!;
    if (_editor.state.hasUnsavedChanges && !_editor.discardChanges()) {
      return false;
    }
    if (!_current(epoch, identity)) return false;
    _editor.cancelPreview();
    _tab = WorkoutWorkspaceTab.history;
    _changed();
    await _refreshHistory();
    return _current(epoch, identity) && _tab == WorkoutWorkspaceTab.history;
  }

  Future<void> retryRestore() async {
    if (!_ready || _editor.state.phase != WorkoutSessionPhase.unavailable) {
      return;
    }
    await _bind(_identity);
  }

  Future<void> refreshHistory({WorkoutHistoryScope? scope}) async {
    if (!_canNavigate || _tab != WorkoutWorkspaceTab.history) return;
    if (scope == null) {
      await _refreshHistory();
    } else {
      _historyActive = true;
      await _history.activate(_identity, scope: scope);
    }
  }

  Future<bool> openSession(String id, {bool discardUnsaved = false}) async {
    final reloadingConflict =
        _ready &&
        !_pending &&
        discardUnsaved &&
        _editor.state.phase == WorkoutSessionPhase.conflict &&
        _editor.state.draft?.id == id;
    if ((!_canNavigate && !reloadingConflict) ||
        (_editor.state.hasUnsavedChanges && !discardUnsaved)) {
      return false;
    }
    final epoch = _epoch, identity = _identity!;
    _tab = WorkoutWorkspaceTab.editor;
    final opened = await _editor.open(id, discardUnsaved: discardUnsaved);
    if (!_current(epoch, identity)) return false;
    _changed();
    return opened;
  }

  Future<bool> begin(
    WorkoutSessionDraft draft, {
    bool discardUnsaved = false,
  }) async {
    if (!_canNavigate || (_editor.state.hasUnsavedChanges && !discardUnsaved)) {
      return false;
    }
    final epoch = _epoch, identity = _identity!;
    _tab = WorkoutWorkspaceTab.editor;
    // Re-read the durable queue before replacing a session. A newly discovered
    // pending command from another store instance must block replacement too.
    _completeFields = false;
    _actionMessage = null;
    await _editor.activate(identity);
    if (!_current(epoch, identity) || !_canNavigate) return false;
    return _editor.edit(draft);
  }

  bool edit(WorkoutSessionDraft draft) => _canEdit && _editor.edit(draft);
  bool replaceSet(String entry, WorkoutSetInput set) =>
      _canEdit && _editor.replaceSet(entry, set);
  bool duplicateSet(String entry, String set) =>
      _applyDraft((d) => _draftEditor.duplicateSet(d, entry, set));

  bool _applyDraft(WorkoutSessionDraft Function(WorkoutSessionDraft) action) {
    final previous = _editor.state.draft;
    if (!_canEdit || previous == null) return false;
    final epoch = _epoch, identity = _identity!;
    try {
      final next = action(previous);
      if (!_current(epoch, identity) ||
          !_canEdit ||
          !identical(_editor.state.draft, previous)) {
        return false;
      }
      _actionMessage = null;
      return _editor.edit(next);
    } catch (_) {
      if (!_current(epoch, identity)) return false;
      _actionMessage =
          'Không thể thay đổi buổi tập. Kiểm tra giới hạn hoặc tải lại.';
      _changed();
      return false;
    }
  }

  Future<bool> createSession({
    required WorkoutDate date,
    required String timezoneIana,
    String title = '',
    bool discardUnsaved = false,
  }) async {
    if (!_canNavigate || (_editor.state.hasUnsavedChanges && !discardUnsaved)) {
      return false;
    }
    final epoch = _epoch, identity = _identity!;
    try {
      if (timezoneIana.trim().isEmpty ||
          timezoneIana != timezoneIana.trim() ||
          timezoneIana.length > 160 ||
          !date.allowsWrite(today: _editor.todayForTimezone(timezoneIana))) {
        throw const FormatException('Invalid workout date/zone');
      }
      final now = _editor.clock();
      if (!now.isUtc) throw const FormatException('UTC clock required');
      final draft = _draftEditor.newSession(
        date: date,
        timezoneIana: timezoneIana,
        createdAt: now,
        title: title,
      );
      if (!_current(epoch, identity)) return false;
      return await begin(draft, discardUnsaved: discardUnsaved);
    } catch (_) {
      if (_current(epoch, identity)) {
        _actionMessage = 'Chưa tạo được buổi tập. Kiểm tra ngày hoặc múi giờ.';
        _changed();
      }
      return false;
    }
  }

  bool addExercise(WorkoutCatalogOption option, WorkoutSide side) =>
      _applyDraft((d) => _draftEditor.addExercise(d, option, side));
  bool removeExercise(String entry, {bool discardSets = false}) => _applyDraft(
    (d) => _draftEditor.removeExercise(d, entry, discardSets: discardSets),
  );
  bool addSet(String entry) =>
      _applyDraft((d) => _draftEditor.addSet(d, entry));
  bool removeSet(String entry, String set) =>
      _applyDraft((d) => _draftEditor.removeSet(d, entry, set));
  bool updateSet(
    String entry,
    String set, {
    String? loadText,
    String? repsText,
    WorkoutSetKind? kind,
    bool? performed,
  }) => _applyDraft(
    (d) => _draftEditor.updateSet(
      d,
      entry,
      set,
      loadText: loadText,
      repsText: repsText,
      kind: kind,
      performed: performed,
    ),
  );
  bool setTitle(String title) =>
      _applyDraft((d) => _draftEditor.details(d, title: title));
  bool setDate(WorkoutDate date) => _applyDraft((d) {
    if (!date.allowsWrite(
      today: _editor.todayForTimezone(d.timezoneIana),
      retainedDate: _editor.state.persisted?.draft.date,
    )) {
      throw const FormatException('Date outside write window');
    }
    return _draftEditor.details(d, date: date);
  });
  bool discardEditorChanges() {
    if (!_canEdit) return false;
    _actionMessage = null;
    return _editor.discardChanges();
  }

  bool cancelPreview() =>
      _ready && _tab == WorkoutWorkspaceTab.editor && _editor.cancelPreview();

  /// Returned server warnings/preview must be shown before NEW user confirmation.
  /// This method NEVER writes. Local-only/test preview paths are not forwarded.
  Future<WorkoutSessionPreview?> prepareSave({
    required WorkoutStatus target,
    bool confirmDemotion = false,
  }) async {
    if (!_canEdit) return null;
    final refresh = refreshCalendar;
    if (refresh != null) {
      final epoch = _epoch, identity = _identity!, draft = _editor.state.draft;
      if (draft == null) return null;
      try {
        await refresh(identity, draft.timezoneIana);
      } catch (_) {
        if (_current(epoch, identity) &&
            _canEdit &&
            identical(_editor.state.draft, draft)) {
          _actionMessage = 'Chưa cập nhật được ngày theo múi giờ. Hãy thử lại.';
          _changed();
        }
        return null;
      }
      if (!_current(epoch, identity) ||
          !_canEdit ||
          !identical(_editor.state.draft, draft)) {
        return null;
      }
    }
    _completeFields = target == WorkoutStatus.completed;
    final local = _editor.preview(
      target: target,
      confirmDemotion: confirmDemotion,
    );
    if (local == null) return null;
    return _editor.requestServerPreview(local);
  }

  Future<bool> confirm(WorkoutSessionPreview preview) async {
    if (!_ready || _tab != WorkoutWorkspaceTab.editor) return false;
    final epoch = _epoch, identity = _identity!;
    final saved = await _editor.confirm(preview);
    if (!_current(epoch, identity)) return false;
    if (saved) await _refreshHistory();
    return saved && _current(epoch, identity);
  }

  Future<bool> retryPending() async {
    if (!_ready || _tab != WorkoutWorkspaceTab.editor) return false;
    final epoch = _epoch, identity = _identity!;
    final saved = await _editor.retryPending();
    if (!_current(epoch, identity)) return false;
    if (saved) await _refreshHistory();
    return saved && _current(epoch, identity);
  }

  @override
  void dispose() {
    _disposed = true;
    _epoch++;
    _identity = null;
    _editor.removeListener(_editorChanged);
    _history.removeListener(_changed);
    _editor.dispose();
    _history.dispose();
    super.dispose();
  }
}
