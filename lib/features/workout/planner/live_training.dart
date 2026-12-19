import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_colors.dart';
import '../application/workout_session_draft.dart';
import '../application/workout_history_controller.dart';
import '../application/workout_workspace_controller.dart';
import '../domain/workout.dart';
import 'book.dart';
import 'live_logic.dart';
import 'live_sheets.dart';

/// Optional, scoped companion for the native workout draft. It never creates
/// a completed workout and never changes the validated workout wire contract.
class LiveTrainer extends StatefulWidget {
  const LiveTrainer({
    required this.book,
    required this.draft,
    required this.observed,
    required this.enabled,
    required this.child,
    this.dateAction,
    super.key,
  });
  final PlanBook book;
  final WorkoutSessionDraft draft;
  final WorkoutWorkspaceController observed;
  final bool enabled;
  final Widget child;
  final Widget? dateAction;
  @override
  LiveTrainerState createState() => LiveTrainerState();
}

class _Access extends InheritedWidget {
  const _Access(this.trainer, this.version, {required super.child});
  final LiveTrainerState trainer;
  final int version;
  @override
  bool updateShouldNotify(_Access oldWidget) =>
      oldWidget.version != version || oldWidget.trainer != trainer;
}

class LiveTrainerState extends State<LiveTrainer> with WidgetsBindingObserver {
  late TrainingClock clock;
  late bool advanced;
  final ticks = ValueNotifier<int>(0);
  Timer? pulse;
  int _version = 0;
  bool _failed = false;
  VoidCallback? _dismiss;
  String? upNext;
  PlanBook get book => widget.book;
  WorkoutSessionDraft get draft => widget.draft;
  Map<String, dynamic> get info => book.metadata(draft.id);
  bool get active =>
      mounted &&
      book.active &&
      book.ready &&
      identical(widget.observed.state.editor.draft, draft);
  bool get complete =>
      widget.observed.state.editor.persisted?.status == WorkoutStatus.completed;
  bool get editable => active && widget.enabled;
  bool get timing => !complete && widget.observed.draftIsToday;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  void _init() {
    _failed = false;
    upNext = null;
    clock = TrainingClock(seconds: info['seconds'] as int? ?? 0);
    if (widget.enabled &&
        timing &&
        widget.observed.state.editor.persisted == null) {
      clock.resume();
    }
    advanced = info['advanced'] == true;
    pulse?.cancel();
    pulse = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  @override
  void didUpdateWidget(LiveTrainer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.book != book ||
        oldWidget.draft.id != draft.id ||
        oldWidget.observed != widget.observed) {
      _dismiss?.call();
      if (clock.restId != null) {
        unawaited(oldWidget.book.restAlarm(null));
      }
      _init();
    } else if (!timing) {
      clock.pause();
      if (clock.restId != null) {
        clock.skip();
        unawaited(book.restAlarm(null));
      }
    } else if (clock.restId != null &&
        !draft.exercises.any(
          (e) => e.sets.any((s) => s.id == clock.restId && s.performed),
        )) {
      clock.skip();
      unawaited(book.restAlarm(null));
    }
    _version++;
  }

  @override
  void dispose() {
    _dismiss?.call();
    pulse?.cancel();
    ticks.dispose();
    if (clock.restId != null) {
      unawaited(book.restAlarm(null));
    }
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!active) return;
    if (state == AppLifecycleState.resumed) {
      _tick();
    }
    if (state == AppLifecycleState.paused && clock.running) {
      _checkpoint();
    }
  }

  void _tick() {
    if (!active || !clock.running) return;
    if (clock.expire()) {
      HapticFeedback.heavyImpact();
      _refresh();
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(
            content: Text('Hết giờ nghỉ'),
            duration: Duration(seconds: 2),
          ),
        );
      }
    }
    ticks.value++;
  }

  void _refresh() {
    if (mounted) setState(() => _version++);
  }

  void _alarm() {
    if (mounted && book.active) unawaited(book.restAlarm(clock.deadline));
  }

  void _restAction(VoidCallback action) {
    if (!editable) return;
    action();
    _alarm();
    _refresh();
  }

  void _toggle() {
    if (!editable || !timing) return;
    if (clock.running) {
      clock.pause();
    } else {
      clock.resume();
    }
    _alarm();
    _checkpoint();
    _refresh();
  }

  void beforeSave() {
    if (!active) return;
    if (clock.restId != null) {
      clock.skip();
      _alarm();
    }
    clock.pause();
    _checkpoint();
    _refresh();
  }

  void _checkpoint() {
    if (!active) return;
    if (!complete && clock.seconds > 0) {
      book.live(draft.id)['seconds'] = clock.seconds;
    }
    final savedBook = book;
    final key = draft.id;
    unawaited(
      savedBook
          .saveLive(key)
          .then((_) {
            if (mounted && book == savedBook && draft.id == key && _failed) {
              setState(() => _failed = false);
            }
          })
          .catchError((Object _) {
            if (mounted && book == savedBook && draft.id == key) {
              setState(() => _failed = true);
            }
          }),
    );
  }

  /// Dismiss only this sheet if the draft/session changes under it.
  Future<T?> _ask<T>(Widget body) async {
    if (!editable || _dismiss != null) return null;
    final controller = widget.observed;
    final captured = draft;
    final capturedBook = book;
    final nav = Navigator.of(context);
    final route = ModalBottomSheetRoute<T>(
      builder: (_) => body,
      useSafeArea: true,
      showDragHandle: true,
      isScrollControlled: true,
      constraints: BoxConstraints(
        maxWidth: 500,
        maxHeight: MediaQuery.sizeOf(context).height * .9,
      ),
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    );
    bool stale = false;
    void cancel() {
      stale = true;
      scheduleMicrotask(() {
        if (nav.mounted && route.isActive) nav.removeRoute(route);
      });
    }

    _dismiss = cancel;
    controller.addListener(cancel);
    try {
      final result = await nav.push(route);
      return !stale &&
              mounted &&
              editable &&
              identical(captured, draft) &&
              book == capturedBook
          ? result
          : null;
    } finally {
      controller.removeListener(cancel);
      _dismiss = null;
    }
  }

  PlanMove? move(WorkoutExerciseDraft e) {
    final t = book.currentTemplate;
    if (t == null || complete) return null;
    bool same(PlanMove m) =>
        m.exerciseId == e.exerciseId &&
        m.basisId == e.basisId &&
        m.side == e.side;
    final index = draft.exercises.indexOf(e);
    if (index >= 0 && index < t.moves.length && same(t.moves[index])) {
      return t.moves[index];
    }
    return t.moves.where(same).singleOrNull;
  }

  Map<String, dynamic> _data(String section, String id) {
    final bucket = info[section];
    return bucket is Map && bucket[id] is Map
        ? Map<String, dynamic>.from(bucket[id] as Map)
        : {};
  }

  Map<String, dynamic> entryInfo(WorkoutExerciseDraft e) {
    final m = move(e);
    return {
      'group': m?.group ?? '',
      'note': m?.note ?? '',
      'rest': m?.rest ?? 90,
      ..._data('entries', e.entryId),
    };
  }

  Map<String, dynamic> setInfo(WorkoutExerciseDraft e, int i) {
    final s = e.sets[i];
    return {
      'drop':
          move(e)?.drop == true &&
          s.kind == WorkoutSetKind.working &&
          i == e.sets.length - 1,
      ..._data('sets', s.id),
    };
  }

  void _put(String section, String id, Map<String, dynamic> value) {
    final data = book.live(draft.id);
    data[section] = {
      if (data[section] is Map) ...Map<String, dynamic>.from(data[section]),
      id: value,
    };
  }

  Future<void> settings(WorkoutExerciseDraft e) async {
    final change = await _ask<Map<String, dynamic>>(
      MovementSheet(
        entryInfo(e),
        groups: [
          for (final item in draft.exercises)
            entryInfo(item)['group'] as String,
        ],
      ),
    );
    if (change == null) return;
    _put('entries', e.entryId, change);
    _checkpoint();
    _refresh();
  }

  Future<void> effort(WorkoutExerciseDraft e, int i) async {
    final s = e.sets[i];
    final change = await _ask<Map<String, dynamic>>(
      EffortSheet(
        setInfo(e, i),
        allowDrop:
            e.mode == WorkoutLoadMode.externalTotal &&
            s.kind == WorkoutSetKind.working,
      ),
    );
    if (change == null) return;
    _put('sets', s.id, change);
    _checkpoint();
    _refresh();
  }

  void _message(String text) {
    if (mounted && book.active) {
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> substitute(WorkoutExerciseDraft e) async {
    if (e.sets.any((s) => s.performed)) {
      _message('Bài đã ghi hiệp. Hãy thêm bài khác để giữ kết quả hiện tại.');
      return;
    }
    final oldMove = move(e);
    final original = oldMove == null ? null : book.currentTemplate;
    final change = await _ask<Substitution>(
      SubstituteSheet(
        catalog: book.catalog,
        original: e,
        templateName: original?.name,
      ),
    );
    if (change == null) return;
    if (!book.catalog.contains(change.option) ||
        change.option.retired ||
        (change.future && book.currentTemplate != original)) {
      _message('Thư viện hoặc mẫu đã thay đổi. Hãy chọn lại bài.');
      return;
    }
    try {
      final next = substituteMovement(
        draft,
        e,
        change.option,
        change.side,
        book.newId,
      );
      if (!widget.observed.edit(next)) return;
      if (change.future && oldMove != null && original != null && book.active) {
        final fresh = PlanMove(
          exerciseId: change.option.exerciseId,
          basisId: change.option.basisId,
          name: change.option.displayName,
          side: change.side,
          sets: oldMove.sets,
          warmups: oldMove.warmups,
          low: oldMove.low,
          high: oldMove.high,
          rest: oldMove.rest,
          group: oldMove.group,
        );
        final update = PlanTemplate(
          id: original.id,
          name: original.name,
          moves: [
            for (final m in original.moves)
              if (identical(m, oldMove)) fresh else m,
          ],
        );
        final source = book;
        try {
          await source.saveTemplate(update);
          if (!mounted || book != source || !source.active) return;
          if (source.currentTemplate == original) {
            source.currentTemplate = update;
          }
          _refresh();
          _message('Đã cập nhật mẫu và thay bài trong bản nháp.');
        } catch (_) {
          if (mounted && book == source) {
            _message('Đã thay trong bản nháp. Chưa lưu được thay đổi vào mẫu.');
          }
        }
      }
    } on FormatException catch (error) {
      _message(error.message);
    }
  }

  void completedSet(WorkoutExerciseDraft e, String id, bool performed) {
    if (!mounted || !widget.enabled || !book.active || !timing) return;
    final current = widget.observed.state.editor.draft;
    if (current?.id != draft.id ||
        current?.exercises
                .where((item) => item.entryId == e.entryId)
                .singleOrNull
                ?.sets
                .where((s) => s.id == id)
                .singleOrNull
                ?.performed !=
            performed) {
      return;
    }
    // updateSet already installed a new draft. Do not route this transition
    // through _restAction, which only accepts taps against the rendered draft.
    if (!performed) {
      if (clock.restId == id) {
        clock.skip();
        _alarm();
        _refresh();
      }
      return;
    }
    if (!clock.running) return;
    final index = e.sets.indexWhere((s) => s.id == id);
    if (index < 0) return;
    final details = entryInfo(e);
    final group = details['group'] as String;
    final part = e.sets[index];
    upNext = null;
    if (group.isNotEmpty && part.kind == WorkoutSetKind.working) {
      final ordinal = e.sets
          .take(index)
          .where((s) => s.kind == WorkoutSetKind.working)
          .length;
      for (final other in draft.exercises) {
        if (other == e || entryInfo(other)['group'] != group) continue;
        final peer = other.sets
            .where((s) => s.kind == WorkoutSetKind.working)
            .elementAtOrNull(ordinal);
        if (peer != null && !peer.performed) {
          upNext = 'Superset $group · Tiếp theo ${other.displayName}';
          break;
        }
      }
    }
    final dropNext =
        index + 1 < e.sets.length &&
        e.mode == WorkoutLoadMode.externalTotal &&
        e.sets[index + 1].kind == WorkoutSetKind.working &&
        !e.sets[index + 1].performed &&
        setInfo(e, index + 1)['drop'] == true;
    if (dropNext) upNext = 'Drop Set · Tiếp tục với mức tạ thấp hơn';
    if (upNext != null) _message(upNext!);
    clock.rest(id, upNext != null ? 0 : details['rest'] as int);
    _alarm();
    _refresh();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _checkpoint();
    });
  }

  Widget _advancedControl() => FilterChip(
    label: const Text('Nâng cao'),
    selected: advanced,
    onSelected: !widget.enabled
        ? null
        : (on) {
            if (!editable) return;
            advanced = on;
            book.live(draft.id)['advanced'] = on;
            _refresh();
            _checkpoint();
          },
  );

  @override
  Widget build(BuildContext context) => _Access(
    this,
    _version,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.dateAction != null) ...[
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              Semantics(
                header: true,
                child: Text(
                  complete
                      ? 'Buổi đã tập'
                      : timing
                      ? 'Đang tập'
                      : 'Buổi tập',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              widget.dateAction!,
            ],
          ),
          const SizedBox(height: 8),
        ],
        DecoratedBox(
          decoration: BoxDecoration(
            color: AppColors.of(context).surfaceSelected,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                if (timing || clock.seconds > 0)
                  ValueListenableBuilder<int>(
                    valueListenable: ticks,
                    builder: (_, value, child) => Wrap(
                      spacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Icon(Icons.schedule_rounded, size: 21),
                        Text(
                          liveTime(clock.seconds),
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                                fontWeight: FontWeight.w800,
                              ),
                        ),
                      ],
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    '${draft.exercises.expand((e) => e.sets).where((s) => s.performed).length}/${draft.exercises.expand((e) => e.sets).length} hiệp',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ),
                if (timing)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.of(context).textPrimary,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                    ),
                    onPressed: widget.enabled ? _toggle : null,
                    icon: Icon(
                      clock.running ? Icons.pause_rounded : Icons.play_arrow,
                    ),
                    label: Text(clock.running ? 'Tạm dừng' : 'Tiếp tục'),
                  ),
              ],
            ),
          ),
        ),
        if (clock.restId != null) ...[
          const SizedBox(height: 8),
          _RestStrip(this),
        ],
        if (_failed)
          TextButton(
            onPressed: _checkpoint,
            child: Text(
              'Chưa lưu chi tiết trên máy. Thử lại',
              style: TextStyle(color: AppColors.of(context).error),
            ),
          ),
        if (draft.exercises.isEmpty)
          Align(alignment: Alignment.centerRight, child: _advancedControl()),
        const SizedBox(height: 12),
        widget.child,
      ],
    ),
  );
}

class _RestStrip extends StatelessWidget {
  const _RestStrip(this.live);
  final LiveTrainerState live;
  @override
  Widget build(BuildContext context) {
    final clock = live.clock;
    final enabled = live.widget.enabled;
    return Material(
      color: AppColors.of(context).paleMint,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          children: [
            ValueListenableBuilder<int>(
              valueListenable: live.ticks,
              builder: (_, value, child) => Text(
                '${clock.running ? 'Nghỉ' : 'Đang dừng'} · ${liveTime(clock.remaining)}',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: AppColors.of(context).secondary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton(
                  onPressed: enabled
                      ? () => live._restAction(() => clock.adjust(-15))
                      : null,
                  child: const Text('−15s'),
                ),
                TextButton(
                  onPressed: enabled
                      ? () => live._restAction(clock.skip)
                      : null,
                  child: const Text('Bỏ nghỉ'),
                ),
                TextButton(
                  onPressed: enabled
                      ? () => live._restAction(() => clock.adjust(15))
                      : null,
                  child: const Text('+15s'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class LiveEntry {
  LiveEntry._(this.trainer, this.entry) {
    final view = trainer.widget.observed.state.history;
    final previousSessions = trainer.book.previous;
    previous = livePrevious(
      sessions: [
        ...previousSessions,
        if (view.phase == WorkoutHistoryPhase.ready) ...view.sessions,
      ],
      owner: trainer.book.ownerId,
      draft: trainer.draft,
      entry: entry,
    );
  }
  final LiveTrainerState trainer;
  final WorkoutExerciseDraft entry;
  late final List<WorkoutSet> previous;
  static LiveEntry? of(BuildContext context, WorkoutExerciseDraft entry) {
    final trainer = context
        .dependOnInheritedWidgetOfExactType<_Access>()
        ?.trainer;
    return trainer == null || !trainer.active
        ? null
        : LiveEntry._(trainer, entry);
  }

  Widget? get advancedControl => entry == trainer.draft.exercises.first
      ? trainer._advancedControl()
      : null;

  Widget? get substituteAction => trainer.complete
      ? null
      : TextButton.icon(
          onPressed: trainer.editable ? () => trainer.substitute(entry) : null,
          icon: const Icon(Icons.swap_horiz_rounded, size: 20),
          label: const Text('Thay bài'),
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 4),
          ),
        );

  Widget header(BuildContext context, String side) {
    final palette = AppColors.of(context);
    final details = trainer.entryInfo(entry);
    final move = trainer.move(entry);
    final note = details['note'] as String;
    final group = details['group'] as String;
    final rest = details['rest'] as int;
    final theme = Theme.of(context).textTheme;
    Widget tag(String label) => DecoratedBox(
      decoration: BoxDecoration(
        color: palette.surfaceSelected,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        child: Text(label, style: theme.labelMedium),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            tag(side),
            if (group.isNotEmpty) tag('Superset $group'),
            TextButton(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                backgroundColor: palette.surfaceSelected,
                foregroundColor: palette.textPrimary,
                minimumSize: const Size(48, 34),
                textStyle: theme.labelMedium,
              ),
              onPressed: trainer.editable
                  ? () => trainer.settings(entry)
                  : null,
              child: Text(rest == 0 ? 'Tắt nghỉ' : 'Nghỉ $rest s'),
            ),
          ],
        ),
        if (note.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(note, style: theme.bodySmall),
          ),
        if (move != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Wrap(
              spacing: 8,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Text('Mục tiêu', style: theme.labelLarge),
                Text('${move.sets} sets · hiệp'),
                Text(
                  '${move.low == move.high ? move.low : '${move.low}–${move.high}'} reps · lần',
                ),
              ],
            ),
          ),
        if (trainer.advanced && entry == trainer.draft.exercises.first)
          Text(
            'RIR, RPE và Drop Set theo hiệp · Superset trong cài đặt bài',
            style: theme.bodySmall,
          ),
      ],
    );
  }

  Widget? row(BuildContext context, int i) {
    final s = entry.sets[i];
    final last = liveAt(previous, entry, i);
    final rest = trainer.clock.restId == s.id;
    final data = trainer.setInfo(entry, i);
    final values = [
      if (data['rir'] != null) 'RIR ${data['rir']}',
      if (data['rpe'] != null) 'RPE ${data['rpe']}',
      if (data['drop'] == true &&
          entry.mode == WorkoutLoadMode.externalTotal &&
          s.kind == WorkoutSetKind.working)
        'Drop Set',
    ];
    if (!rest && last == null && !trainer.advanced && values.isEmpty) {
      return null;
    }
    final kg = last?.load?.decimal
        .replaceFirst(RegExp(r'\.?0+$'), '')
        .replaceFirst('.', ',');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (last != null)
          TextButton.icon(
            key: ValueKey('live-copy-${s.id}'),
            icon: Icon(
              s.performed ? Icons.history_rounded : Icons.content_copy_rounded,
              size: 17,
            ),
            style: TextButton.styleFrom(
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              disabledForegroundColor: AppColors.of(context).textSecondary,
            ),
            onPressed: !trainer.editable || s.performed
                ? null
                : () {
                    if (!trainer.editable ||
                        !trainer.draft.exercises.contains(entry)) {
                      return;
                    }
                    trainer.widget.observed.updateSet(
                      entry.entryId,
                      s.id,
                      loadText: kg ?? '',
                      repsText: last.reps.toString(),
                    );
                  },
            label: Text(
              'Lần trước · ${kg == null ? '' : '$kg kg × '}${last.reps} reps',
              textAlign: TextAlign.left,
            ),
          ),
        if (trainer.advanced || values.isNotEmpty)
          TextButton.icon(
            style: TextButton.styleFrom(
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.symmetric(horizontal: 6),
            ),
            icon: const Icon(Icons.bolt_rounded, size: 18),
            label: Text(
              values.isEmpty ? 'RIR · RPE · Chi tiết' : values.join(' · '),
            ),
            onPressed: trainer.editable ? () => trainer.effort(entry, i) : null,
          ),
        if (rest) _RestStrip(trainer),
      ],
    );
  }
}
