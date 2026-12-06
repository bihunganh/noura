import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/noura_inline_message.dart';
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
    this.creationScope,
    this.saveAvailable = true,
    super.key,
  });

  final WorkoutWorkspaceController controller;
  final bool saveAvailable;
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
  int _operation = 0;
  int _notifications = 0;
  bool _creating = false;
  String? _creationError;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
  }

  @override
  void didUpdateWidget(covariant WorkoutWorkspaceView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller.removeListener(_changed);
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

  void _changed() {
    _notifications++;
    if (widget.controller.state.phase != WorkoutWorkspacePhase.ready) {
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
    super.dispose();
  }

  Future<void> _createSession() async {
    final observed = widget.controller;
    final state = observed.state;
    if (_creating ||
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
      if (!current() || notifications != _notifications) return;
      final created = await observed.createSession(
        date: defaults.date,
        timezoneIana: defaults.timezoneIana,
      );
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

  @override
  Widget build(BuildContext context) {
    final ready = widget.controller.state.phase == WorkoutWorkspacePhase.ready;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (ready && _creating)
            const NouraInlineMessage(
              key: WorkoutWorkspaceView.creatingKey,
              message: 'Đang kiểm tra lưu trữ để tạo buổi tập...',
              tone: NouraMessageTone.information,
            ),
          if (ready && _creationError != null)
            NouraInlineMessage(
              key: WorkoutWorkspaceView.creationErrorKey,
              message: _creationError!,
              tone: NouraMessageTone.error,
            ),
          ExcludeFocus(
            excluding: _creating,
            child: IgnorePointer(
              ignoring: _creating,
              child: WorkoutWorkspaceFrame(
                controller: widget.controller,
                exerciseLabels: widget.exerciseLabels,
                onNewSession: () => unawaited(_createSession()),
                editorBuilder: (_, _, controller) => WorkoutSessionEditorPanel(
                  controller: controller,
                  catalog: widget.catalog,
                  chooseDate: widget.chooseDate,
                  saveAvailable: widget.saveAvailable,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
