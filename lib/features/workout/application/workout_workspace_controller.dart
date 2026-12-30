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
    this.recentOnly = false,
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

  final bool recentOnly;
  final WorkoutSessionController _editor;
  String? get signedOwner => _ready ? _identity?.ownerId : null;
  WorkoutHistoryScope _range(DateTime start, DateTime end) {
    WorkoutDate date(DateTime d) =>
        WorkoutDate.parse(d.toIso8601String().split('T').first);
    return WorkoutHistoryScope(from: date(start), to: date(end));
  }

  Future<void>? _openingHistory;
  Future<List<WorkoutSession>> readRange(DateTime start, DateTime end) async {
    final identity = _identity;
    final epoch = _epoch;
    if (!_canNavigate || identity == null) throw StateError('Phiên đã đổi');
    final scope = _range(start, end);
    // A quick tap on Calendar or History can request a month while the
    // opening two-month snapshot is still in flight. Never cache a finished
    // snapshot, join across owners or use a partial page.
    final opening = _openingHistory;
    final window = _history.state.scope;
    if (opening != null &&
        _history.state.phase == WorkoutHistoryPhase.loading &&
        window.exerciseId == null &&
        window.from != null &&
        window.to != null &&
        scope.from!.compareTo(window.from!) >= 0 &&
        scope.to!.compareTo(window.to!) <= 0) {
      await opening;
      final result = _history.state;
      if (!_current(epoch, identity) ||
          !identical(result.scope, window) ||
          result.phase != WorkoutHistoryPhase.ready) {
        throw StateError('Chưa đọc đủ lịch sử');
      }
      return List.unmodifiable(result.sessions.where(scope.contains));
    }
    final reader = WorkoutHistoryController(gateway: _history.gateway);
    try {
      await reader.activate(identity, scope: scope);
      if (!_current(epoch, identity) ||
          reader.state.phase != WorkoutHistoryPhase.ready) {
        throw StateError('Chưa đọc đủ lịch sử');
      }
      return reader.state.sessions;
    } finally {
      reader.dispose();
    }
  }

  WorkoutHistoryScope? get recentScope {
    if (!recentOnly) return null;
    final now = DateTime.now();
    return _range(
      DateTime(now.year, now.month - 1, 1),
      DateTime(now.year, now.month + 1, 0),
    );
  }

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

  // Local sentence input survives only an explicit rename. A different
  // draft (even with the same record id), date, or session gets a fresh key.
  Object _inputScope = Object();
  Object get inputScope => _inputScope;
  WorkoutSessionDraft? _inputDraft;
  WorkoutSessionDraft? _renaming;

  void _editorChanged() {
    if (_disposed) return;
    _actionMessage = null;
    final draft = _editor.state.draft;
    if (!identical(draft, _inputDraft)) {
      if (draft == null || !identical(draft, _renaming)) {
        _inputScope = Object();
      }
      _inputDraft = draft;
    }
    _fields = draft == null
        ? null
        : WorkoutEditorFields(draft, requireComplete: _completeFields);
    if (_pending) {
      _tab = WorkoutWorkspaceTab.editor;
      if (_historyActive) {
        _historyActive = false;
        _openingHistory = null;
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
    _inputScope = Object();
    _inputDraft = null;
    final epoch = ++_epoch;
    _binding = true;
    _fields = null;
    _completeFields = false;
    _actionMessage = null;
    _identity = identity;
    _historyActive = false;
    _openingHistory = null;
    _tab = WorkoutWorkspaceTab.history;
    // Both calls synchronously clear visible data before either async restore.
    final restore = _editor.activate(identity);
    await _history.activate(null);
    await restore;
    if (_disposed || epoch != _epoch || !identical(_identity, identity)) return;
    _binding = false;
    if (identity != null && _pending) _tab = WorkoutWorkspaceTab.editor;
    _changed();
    if (identity == null || !_canNavigate) return;
    // The planner can open as soon as the durable queue is restored. History
    // clears synchronously, then publishes a complete, session-bound snapshot.
    final refresh = _refreshHistory();
    if (recentOnly) {
      _openingHistory = refresh;
      unawaited(
        refresh.whenComplete(() {
          if (identical(_openingHistory, refresh)) _openingHistory = null;
        }),
      );
    } else {
      await refresh;
    }
  }

  Future<void> _refreshHistory() async {
    if (!_canNavigate) return;
    if (!_historyActive) {
      _historyActive = true;
      await _history.activate(_identity, scope: recentScope);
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

  bool _applyDraft(
    WorkoutSessionDraft Function(WorkoutSessionDraft) action, {
    bool rename = false,
  }) {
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
      if (!rename) return _editor.edit(next);
      _renaming = next;
      try {
        return _editor.edit(next);
      } finally {
        _renaming = null;
      }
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
      _applyDraft((d) => _draftEditor.details(d, title: title), rename: true);

  /// Interpret "today" against the same owner calendar as manual date edits.
  /// A missing or expired calendar cannot safely resolve relative dates.
  bool get draftIsToday => draftMatchesDay();
  bool draftMatchesDay({bool yesterday = false}) {
    final draft = _editor.state.draft;
    if (!_canEdit || draft == null) return false;
    try {
      final today = _editor.todayForTimezone(draft.timezoneIana);
      return today.calendar.difference(draft.date.calendar).inDays ==
          (yesterday ? 1 : 0);
    } catch (_) {
      return false;
    }
  }

  /// Resolve an expired date hint for natural input without rebinding the
  /// workspace, changing the selected date or requesting a save preview.
  Future<bool> ensureDraftToday() => ensureDraftDay();
  Future<bool> ensureDraftDay({bool yesterday = false}) async {
    final draft = _editor.state.draft;
    if (!_canEdit || draft == null) return false;
    final epoch = _epoch, identity = _identity!;
    bool current() =>
        _current(epoch, identity) &&
        _canEdit &&
        identical(draft, _editor.state.draft);
    try {
      final today = _editor.todayForTimezone(draft.timezoneIana);
      return current() &&
          today.calendar.difference(draft.date.calendar).inDays ==
              (yesterday ? 1 : 0);
    } catch (_) {
      final refresh = refreshCalendar;
      if (refresh == null || !current()) return false;
      try {
        await refresh(identity, draft.timezoneIana);
        return current() && draftMatchesDay(yesterday: yesterday) && current();
      } catch (_) {
        return false;
      }
    }
  }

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
