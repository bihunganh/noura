import 'dart:async';
import '../../planner/book.dart';
import '../../planner/calendar.dart';
import '../../planner/hub.dart';
import '../../planner/history.dart';
import '../../application/workout_session_controller.dart';
import '../../application/workout_session_draft.dart';
import '../../application/workout_set_input.dart';
import '../../application/workout_history_controller.dart';

import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/noura_inline_message.dart';
import '../../application/workout_personal.dart';
import '../../application/workout_catalog_option.dart';
import '../../application/workout_workspace_controller.dart';
import '../../domain/workout.dart';
import 'workout_session_editor_panel.dart';
import 'workout_workspace_frame.dart';

/// Resolved by the host at the user's click, using its current profile context.
/// IDs, audit clock and date-window validation remain in the application layer.
final class WorkoutNewSessionDefaults {
  const WorkoutNewSessionDefaults({
    required this.date,
    required this.timezoneIana,
  });

  final WorkoutDate date;
  final String timezoneIana;
}

/// Scrollable composition; host owns controller/auth/catalog and route lifecycle.
/// This view neither binds authentication nor fetches/provisions a catalog.
class WorkoutWorkspaceView extends StatefulWidget {
  const WorkoutWorkspaceView({
    required this.controller,
    required this.catalog,
    required this.exerciseLabels,
    required this.newSessionDefaults,
    required this.chooseDate,
    this.resolveNewSessionDefaults,
    this.createPersonal,
    this.checkPersonal,
    this.creationScope,
    this.saveAvailable = true,
    this.openExercises = false,
    this.initialTab = 0,
    super.key,
  });

  final WorkoutWorkspaceController controller;
  final bool saveAvailable;
  final bool openExercises;
  final int initialTab;
  final WorkoutPersonalCreate? createPersonal;
  final WorkoutPersonalCreate? checkPersonal;
  final List<WorkoutCatalogOption> catalog;
  final Map<WorkoutExerciseKey, String> exerciseLabels;
  final WorkoutNewSessionDefaults Function() newSessionDefaults;
  final WorkoutDateChooser chooseDate;
  final Future<WorkoutNewSessionDefaults> Function()? resolveNewSessionDefaults;
  final Object? creationScope;

  static const creatingKey = Key('workout-view-creating');
  static const creationErrorKey = Key('workout-view-creation-error');

  @override
  State<WorkoutWorkspaceView> createState() => _WorkoutWorkspaceViewState();
}

class _WorkoutWorkspaceViewState extends State<WorkoutWorkspaceView> {
  final _scroll = ScrollController(keepScrollOffset: false);
  late WorkoutWorkspaceTab _tab;
  int _operation = 0;
  int _notifications = 0;
  late WorkoutHistoryState _lastHistory;
  bool _creating = false;
  bool _libraryConsumed = false;
  bool _browse = false;
  int? _returnTab;
  HistoryPeriod? _openingPeriod;
  HistoryPeriod? _returnPeriod;
  PlanBook? _book;
  String? _linked;
  void _observeCompletion() {
    final book = _book;
    final editor = widget.controller.state.editor;
    final saved = editor.result?.saved;
    if (book == null ||
        !book.active ||
        saved == null ||
        editor.phase != WorkoutSessionPhase.saved ||
        saved.ownerId != book.ownerId ||
        saved.status != WorkoutStatus.completed ||
        _linked == saved.draft.id) {
      return;
    }
    final id = saved.draft.id;
    if (book.metadata(id)['slot'] == null) return;
    _linked = id;
    unawaited(
      book.complete(id).catchError((Object _) {
        if (mounted && book.active) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Đã lưu buổi tập. Hãy ghép lại trong Lịch tập.'),
            ),
          );
        }
      }),
    );
  }

  String? _creationError;

  @override
  void initState() {
    super.initState();
    _tab = widget.controller.state.tab;
    _lastHistory = widget.controller.state.history;
    widget.controller.addListener(_changed);
  }

  @override
  void didUpdateWidget(covariant WorkoutWorkspaceView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      _libraryConsumed = false;
      _returnTab = null;
      _openingPeriod = _returnPeriod = null;
      oldWidget.controller.removeListener(_changed);
      _resetPosition();
      _operation++;
      _creating = false;
      _creationError = null;
      widget.controller.addListener(_changed);
    } else if (oldWidget.creationScope != widget.creationScope) {
      _operation++;
      _creating = false;
      _creationError = null;
    }
  }

  void _resetPosition() {
    _tab = widget.controller.state.tab;
    _lastHistory = widget.controller.state.history;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients && _scroll.offset != 0) {
        _scroll.jumpTo(0);
      }
    });
  }

  void _changed() {
    // A page of the background history may arrive during an explicit
    // new-session click. Only unrelated history notifications are harmless.
    final history = widget.controller.state.history;
    if (identical(_lastHistory, history)) _notifications++;
    _lastHistory = history;
    _observeCompletion();
    if (widget.controller.state.tab != _tab) {
      if (widget.controller.state.tab == WorkoutWorkspaceTab.editor) {
        _returnPeriod = _openingPeriod;
        _openingPeriod = null;
        _libraryConsumed = true;
        _browse = false;
      } else if (widget.controller.state.phase == WorkoutWorkspacePhase.ready) {
        // showHistory has accepted the transition, including any discard prompt.
        // The planner is remounted here and otherwise defaults to Overview.
        _returnTab = TrainingHub.historyTab;
        _libraryConsumed = true;
        _browse = false;
      }
      _resetPosition();
    }
    if (widget.controller.state.phase != WorkoutWorkspacePhase.ready) {
      _returnTab = null;
      _openingPeriod = _returnPeriod = null;
      _operation++;
      _creating = false;
      _creationError = null;
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _operation++;
    widget.controller.removeListener(_changed);
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _createSession({
    WorkoutCatalogOption? option,
    WorkoutSide? side,
    PlanTemplate? plan,
    CalendarSlot? slot,
    WorkoutSession? repeat,
  }) async {
    final observed = widget.controller;
    final book = _book;
    final moves = <WorkoutExerciseDraft>[];
    final planned = plan != null || repeat != null || slot != null;
    if (planned) {
      if (book == null ||
          !book.ready ||
          !book.active ||
          repeat != null && repeat.ownerId != book.ownerId) {
        return;
      }
      try {
        final template =
            plan ?? (repeat == null ? null : repeatTemplate(repeat, book));
        for (final m in template?.moves ?? const <PlanMove>[]) {
          final item = widget.catalog
              .where(
                (o) =>
                    !o.retired &&
                    o.exerciseId == m.exerciseId &&
                    o.basisId == m.basisId &&
                    o.allowedSides.contains(m.side),
              )
              .single;
          final prior = repeat?.exercises
              .where(
                (e) => e.sets.any(
                  (s) => s.performed && s.kind == WorkoutSetKind.working,
                ),
              )
              .elementAt(moves.length)
              .sets
              .where((s) => s.performed)
              .toList();
          moves.add(
            item.createEntry(entryId: book.newId(), side: m.side).withSets([
              for (int i = 0; i < m.warmups + m.sets; i++)
                WorkoutSetInput(
                  id: book.newId(),
                  mode: item.mode,
                  kind:
                      prior?[i].kind ??
                      (i < m.warmups
                          ? WorkoutSetKind.warmup
                          : WorkoutSetKind.working),
                  performed: false,
                  loadText:
                      prior?[i].load?.decimal ?? (i < m.warmups ? '' : m.load),
                  repsText:
                      prior?[i].reps.toString() ??
                      (i < m.warmups ? '' : m.high.toString()),
                ),
            ]),
          );
        }
        if (moves.isEmpty && template != null) throw StateError('Empty');
      } catch (_) {
        setState(
          () => _creationError =
              'Bài trong mẫu không còn phù hợp. Hãy chỉnh lại giáo án.',
        );
        return;
      }
    }
    final state = observed.state;
    bool validOption() =>
        option == null ||
        (!option.retired &&
            option.allowedSides.contains(side) &&
            widget.catalog.contains(option));
    if (!validOption() ||
        _creating ||
        state.phase != WorkoutWorkspacePhase.ready ||
        !state.canNavigate ||
        state.requiresDiscardConfirmation) {
      return;
    }
    final operation = ++_operation;
    final notifications = _notifications;
    bool current() =>
        mounted &&
        operation == _operation &&
        identical(observed, widget.controller);
    setState(() {
      _creating = true;
      _creationError = null;
    });
    try {
      final resolver = widget.resolveNewSessionDefaults;
      final defaults = resolver == null
          ? widget.newSessionDefaults()
          : await resolver();
      // Host reads may not rebind/mutate the workspace and then apply an old
      // click. Scope changes also invalidate a pending preference lookup.
      if (!current() || notifications != _notifications || !validOption()) {
        return;
      }
      final created = await observed.createSession(
        title: slot?.title ?? plan?.name ?? repeat?.title ?? '',
        date: slot == null
            ? defaults.date
            : WorkoutDate.parse(calendarKey(slot.day)),
        timezoneIana: defaults.timezoneIana,
      );
      if (current() &&
          created &&
          book != null &&
          book.active &&
          book.ownerId == observed.signedOwner) {
        book.currentTemplate = plan;
        final draft = observed.state.editor.draft;
        if (draft != null && draft.exercises.isEmpty && planned) {
          if (moves.isNotEmpty && !observed.edit(draft.withExercises(moves))) {
            _creationError = 'Không thể điền bài từ mẫu.';
            return;
          }
          if (slot != null) {
            book.live(draft.id)['slot'] = slot.id;
            try {
              await book.saveLive(draft.id);
            } catch (_) {
              if (current()) {
                _creationError = 'Chưa lưu được liên kết lịch trên máy.';
              }
            }
          }
        }
      }
      if (current() && created && option != null && side != null) {
        // Selection on the shortcut is an explicit draft action. Recheck the
        // catalog after the timezone lease and pending queue have both settled.
        final now = observed.state;
        if (!validOption() ||
            !now.canNavigate ||
            now.tab != WorkoutWorkspaceTab.editor ||
            now.editor.draft?.exercises.isEmpty != true ||
            !observed.addExercise(option, side)) {
          _creationError = 'Chưa thêm được bài. Hãy chọn lại trong buổi tập.';
        }
      }
      if (current() &&
          !created &&
          observed.state.phase == WorkoutWorkspacePhase.ready) {
        _creationError =
            'Chưa tạo được buổi tập. Kiểm tra trạng thái lưu, ngày và múi giờ rồi thử lại.';
      }
    } catch (_) {
      if (current() && observed.state.phase == WorkoutWorkspacePhase.ready) {
        _creationError =
            'Chưa có ngày và múi giờ phù hợp để tạo buổi tập. Hãy thử lại.';
      }
    } finally {
      if (current()) setState(() => _creating = false);
    }
  }

  // Only a detail opened from History owns an inner Back destination.
  // WorkoutPage retains its existing unsaved-change and pending-write guards.
  bool get _canReturnToHistory {
    final state = widget.controller.state;
    return _returnPeriod != null &&
        state.phase == WorkoutWorkspacePhase.ready &&
        state.tab == WorkoutWorkspaceTab.editor &&
        state.editor.persisted != null &&
        state.canNavigate &&
        state.editor.pending == null &&
        !state.requiresDiscardConfirmation;
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.controller.state;
    final ready = state.phase == WorkoutWorkspacePhase.ready;
    final book = PlanBook.maybeOf(context);
    _book =
        book != null &&
            book.active &&
            book.ownerId == widget.controller.signedOwner
        ? book
        : null;
    if (_book != null) {
      book!.catalog = widget.catalog;
      // A new host must never inherit the previous read while refreshing.
      book.previous = state.history.sessions;
    }
    final planner =
        _book != null &&
        ready &&
        state.canNavigate &&
        state.tab == WorkoutWorkspaceTab.history &&
        !state.requiresDiscardConfirmation;
    final browse =
        (widget.openExercises || _browse) &&
        !_libraryConsumed &&
        ready &&
        state.tab == WorkoutWorkspaceTab.history &&
        state.canNavigate &&
        !state.requiresDiscardConfirmation &&
        state.editor.pending == null;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return SingleChildScrollView(
      controller: _scroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.only(top: AppSpacing.xs, bottom: AppSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (ready && !widget.saveAvailable) ...[
            const NouraInlineMessage(
              message:
                  'Chưa thể lưu buổi tập. Bạn có thể nhập thử và bỏ thay đổi trước khi rời màn hình.',
              tone: NouraMessageTone.warning,
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          if (ready && _creating) ...[
            Semantics(
              key: WorkoutWorkspaceView.creatingKey,
              liveRegion: true,
              child: Material(
                color: AppColors.of(context).surfacePrimary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadii.control),
                  side: BorderSide(
                    color: AppColors.of(
                      context,
                    ).information.withValues(alpha: 0.35),
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.sm + 2),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(AppRadii.pill),
                        child: LinearProgressIndicator(
                          value: reduceMotion ? 1 : null,
                          minHeight: 3,
                          color: AppColors.of(context).information,
                          backgroundColor: AppColors.of(
                            context,
                          ).information.withValues(alpha: 0.16),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs + 2),
                      Row(
                        children: [
                          Icon(
                            Icons.hourglass_top_rounded,
                            size: 18,
                            color: AppColors.of(context).information,
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          Expanded(
                            child: Text(
                              'Đang chuẩn bị buổi tập mới…',
                              style: Theme.of(context).textTheme.bodyMedium
                                  ?.copyWith(
                                    color: AppColors.of(context).textPrimary,
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          if (ready && _creationError != null) ...[
            NouraInlineMessage(
              key: WorkoutWorkspaceView.creationErrorKey,
              message: _creationError!,
              tone: NouraMessageTone.error,
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          if (browse && _browse)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() {
                  _browse = false;
                  _libraryConsumed = true;
                  _returnTab = 2;
                }),
                icon: const Icon(Icons.arrow_back),
                label: const Text('Trở lại giáo án'),
              ),
            ),
          ExcludeFocus(
            excluding: _creating,
            child: IgnorePointer(
              ignoring: _creating,
              child: browse
                  ? WorkoutSessionEditorPanel(
                      key: const Key('workout-browse-library'),
                      controller: widget.controller,
                      catalog: widget.catalog,
                      chooseDate: widget.chooseDate,
                      saveAvailable: widget.saveAvailable,
                      onStartWithExercise: (option, side) =>
                          unawaited(_createSession(option: option, side: side)),
                    )
                  : planner
                  ? TrainingHub(
                      key: ObjectKey(_book),
                      book: _book!,
                      controller: widget.controller,
                      initial: _returnTab ?? widget.initialTab,
                      initialPeriod: _returnPeriod,
                      rememberPeriod: (period) => _openingPeriod = period,
                      start: (t, s, r) =>
                          _createSession(plan: t, slot: s, repeat: r),
                      browse: () => setState(() {
                        _browse = true;
                        _libraryConsumed = false;
                        _resetPosition();
                      }),
                    )
                  : PopScope(
                      canPop: !_canReturnToHistory,
                      onPopInvokedWithResult: (didPop, _) {
                        if (!didPop && mounted && _canReturnToHistory) {
                          unawaited(widget.controller.showHistory());
                        }
                      },
                      child: WorkoutWorkspaceFrame(
                        controller: widget.controller,
                        exerciseLabels: widget.exerciseLabels,
                        catalog: widget.catalog,
                        onNewSession: () => unawaited(_createSession()),
                        editorBuilder: (_, _, controller) =>
                            WorkoutSessionEditorPanel(
                              controller: controller,
                              catalog: widget.catalog,
                              createPersonal: widget.createPersonal,
                              checkPersonal: widget.checkPersonal,
                              chooseDate: widget.chooseDate,
                              saveAvailable: widget.saveAvailable,
                            ),
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
