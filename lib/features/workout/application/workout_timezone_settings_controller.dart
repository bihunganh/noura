import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../auth/domain/auth_models.dart';
import '../data/supabase_workout_session_source.dart';
import '../data/supabase_workout_timezone_gateway.dart';
import 'workout_session_controller.dart';

enum WorkoutTimezoneSettingsPhase {
  locked,
  loading,
  missing,
  ready,
  saving,
  conflict,
  uncertain,
  failed,
}

final class WorkoutTimezoneSettingsState {
  const WorkoutTimezoneSettingsState({
    required this.phase,
    this.preference,
    this.selection,
    this.message,
  });
  final WorkoutTimezoneSettingsPhase phase;
  final WorkoutTimezonePreference? preference;
  final String? selection;
  final String? message;
  bool get canSelect =>
      phase == WorkoutTimezoneSettingsPhase.ready ||
      phase == WorkoutTimezoneSettingsPhase.missing;
  bool get canSave =>
      canSelect &&
      preference != null &&
      selection != null &&
      selection != preference!.timezoneIana;
}

/// Owns settings state only, never workspace/drafts/SDK/auth/gateway lifecycle.
/// A settings save must originate from the user's explicit Save action.
final class WorkoutTimezoneSettingsController extends ChangeNotifier {
  WorkoutTimezoneSettingsController({
    required this.source,
    required this.auth,
    required this.gateway,
    this.timeout = const Duration(seconds: 15),
  }) {
    source.addListener(_reconcile);
    auth.addListener(_reconcile);
    _reconcile();
  }
  final SupabaseWorkoutSessionSource source;
  final ValueListenable<AuthSessionState> auth;
  final WorkoutTimezoneGateway gateway;
  final Duration timeout;
  bool _disposed = false;
  int _epoch = 0;
  WorkoutIdentity? _identity;
  WorkoutTimezoneSettingsState _state = const WorkoutTimezoneSettingsState(
    phase: WorkoutTimezoneSettingsPhase.locked,
  );
  WorkoutTimezoneSettingsState get state => _state;
  WorkoutIdentity? get _eligible {
    final identity = source.identity;
    return source.phase == WorkoutSdkSessionPhase.ready &&
            identity != null &&
            auth.value.status == AuthStatus.signedInComplete &&
            auth.value.userId == identity.ownerId
        ? identity
        : null;
  }

  bool _current(int epoch, WorkoutIdentity identity) =>
      !_disposed && epoch == _epoch && identical(_eligible, identity);
  void _emit(WorkoutTimezoneSettingsState state) {
    if (!_disposed) {
      _state = state;
      notifyListeners();
    }
  }

  void _reconcile() {
    if (_disposed) return;
    final identity = _eligible;
    if (identity == null) {
      _epoch++;
      _identity = null;
      _emit(
        const WorkoutTimezoneSettingsState(
          phase: WorkoutTimezoneSettingsPhase.locked,
        ),
      );
    } else if (!identical(identity, _identity)) {
      _identity = identity;
      unawaited(_load(identity));
    }
  }

  Future<void> _load(WorkoutIdentity identity) async {
    final epoch = ++_epoch;
    _emit(
      const WorkoutTimezoneSettingsState(
        phase: WorkoutTimezoneSettingsPhase.loading,
      ),
    );
    try {
      if (!_current(epoch, identity)) return;
      final lease = source.capture(identity);
      if (!_current(epoch, identity) || !lease.isCurrent) return;
      final pref = await gateway.read(lease).timeout(timeout);
      if (!_current(epoch, identity)) return;
      if (!lease.isCurrent || !identical(pref.identity, identity)) {
        throw StateError('Stale preference');
      }
      _emit(
        WorkoutTimezoneSettingsState(
          phase: pref.configured
              ? WorkoutTimezoneSettingsPhase.ready
              : WorkoutTimezoneSettingsPhase.missing,
          preference: pref,
          selection: pref.timezoneIana,
        ),
      );
    } catch (_) {
      if (_current(epoch, identity)) {
        _emit(
          const WorkoutTimezoneSettingsState(
            phase: WorkoutTimezoneSettingsPhase.failed,
            message: 'Chưa tải được múi giờ mặc định. Hãy tải lại.',
          ),
        );
      }
    }
  }

  /// Explicit read/reconciliation only. Never resend a previous mutation.
  Future<void> reload() async {
    final identity = _eligible;
    if (_disposed ||
        identity == null ||
        _state.phase == WorkoutTimezoneSettingsPhase.saving ||
        _state.phase == WorkoutTimezoneSettingsPhase.loading) {
      return;
    }
    await _load(identity);
  }

  bool select(String zone) {
    if (_disposed || !_state.canSelect) return false;
    final valid =
        zone == zone.trim() &&
        zone.length <= 160 &&
        (zone == 'UTC' ||
            RegExp(r'^[A-Za-z_]+(/[A-Za-z0-9_+.-]+)+$').hasMatch(zone)) &&
        !zone.startsWith('posix/') &&
        !zone.startsWith('right/');
    _emit(
      WorkoutTimezoneSettingsState(
        phase: _state.phase,
        preference: _state.preference,
        selection: valid ? zone : null,
        message: valid ? null : 'Hãy chọn tên múi giờ hợp lệ.',
      ),
    );
    return valid;
  }

  Future<bool> saveSelection() async {
    final identity = _eligible,
        previous = _state.preference,
        selection = _state.selection;
    if (_disposed ||
        identity == null ||
        !_state.canSave ||
        previous == null ||
        selection == null ||
        !identical(previous.identity, identity)) {
      return false;
    }
    final epoch = ++_epoch;
    _emit(
      WorkoutTimezoneSettingsState(
        phase: WorkoutTimezoneSettingsPhase.saving,
        preference: previous,
        selection: selection,
      ),
    );
    try {
      if (!_current(epoch, identity)) return false;
      final lease = source.capture(identity);
      if (!_current(epoch, identity) || !lease.isCurrent) return false;
      final saved = await gateway
          .save(lease, previous: previous, timezoneIana: selection)
          .timeout(timeout);
      if (!_current(epoch, identity)) return false;
      if (!lease.isCurrent ||
          !identical(saved.identity, identity) ||
          saved.timezoneIana != selection ||
          saved.version != previous.version + 1) {
        throw const WorkoutTimezoneFailure(
          WorkoutTimezoneFailureReason.uncertain,
          mayHaveWritten: true,
        );
      }
      _emit(
        WorkoutTimezoneSettingsState(
          phase: WorkoutTimezoneSettingsPhase.ready,
          preference: saved,
          selection: saved.timezoneIana,
          message:
              'Đã lưu mặc định cho buổi mới. Buổi đang sửa và lịch sử giữ nguyên.',
        ),
      );
      return true;
    } catch (error) {
      if (!_current(epoch, identity)) return false;
      final reason = error is WorkoutTimezoneFailure
          ? error.reason
          : WorkoutTimezoneFailureReason.uncertain;
      final uncertain =
          error is! WorkoutTimezoneFailure ||
          error.mayHaveWritten ||
          reason == WorkoutTimezoneFailureReason.uncertain;
      _emit(
        WorkoutTimezoneSettingsState(
          phase: uncertain
              ? WorkoutTimezoneSettingsPhase.uncertain
              : reason == WorkoutTimezoneFailureReason.conflict
              ? WorkoutTimezoneSettingsPhase.conflict
              : previous.configured
              ? WorkoutTimezoneSettingsPhase.ready
              : WorkoutTimezoneSettingsPhase.missing,
          preference: previous,
          selection: selection,
          message: uncertain
              ? 'Chưa rõ kết quả lưu. Tải lại để đối chiếu trước khi lưu tiếp.'
              : reason == WorkoutTimezoneFailureReason.conflict
              ? 'Mặc định đã thay đổi ở nơi khác. Tải lại rồi chọn và lưu lại nếu cần.'
              : 'Chưa lưu được múi giờ. Kiểm tra lựa chọn hoặc tải lại.',
        ),
      );
      return false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _epoch++;
    source.removeListener(_reconcile);
    auth.removeListener(_reconcile);
    _state = const WorkoutTimezoneSettingsState(
      phase: WorkoutTimezoneSettingsPhase.locked,
    );
    super.dispose();
  }
}
