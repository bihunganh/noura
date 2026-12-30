import '../domain/assistant_action.dart';

/// A domain adapter can prove the request never reached the writer.
final class NotSubmitted implements Exception {
  const NotSubmitted();
}

enum ActionStage {
  idle,
  preparing,
  preview,
  submitting,
  applied,
  unknown,
  rejected,
  revoked,
}

/// Capability issued only by an adapter bound to the current host.
/// Its writer owns the durable journal and receipt verification.
final class PreparedAction {
  PreparedAction({
    required this.input,
    required this.summary,
    required Iterable<String> warnings,
    required this.valid,
    required this._submit,
    required this._discard,
  }) : warnings = List.unmodifiable(warnings);
  final AssistantAction input;
  final String summary;
  final List<String> warnings;
  final bool Function() valid;
  final Future<bool> Function() _submit;
  final void Function() _discard;
  bool _used = false;
  void discard() {
    if (!_used) {
      _used = true;
      _discard();
    }
  }
}

typedef PrepareAction = Future<PreparedAction> Function(AssistantAction);

final class ActionCoordinator {
  ActionCoordinator(this.current, this.prepare);
  final bool Function() current;
  final PrepareAction prepare;
  ActionStage _stage = ActionStage.idle;
  ActionStage get stage => current() ? _stage : ActionStage.revoked;
  PreparedAction? _ticket;
  PreparedAction? get preview => stage == ActionStage.preview ? _ticket : null;
  int _epoch = 0;
  bool get editable =>
      current() &&
      const {
        ActionStage.idle,
        ActionStage.preview,
        ActionStage.rejected,
      }.contains(_stage);
  void cancel() {
    if (!editable) return;
    _epoch++;
    final old = _ticket;
    _ticket = null;
    _stage = ActionStage.idle;
    old?.discard();
  }

  void revoke() {
    _epoch++;
    final old = _ticket;
    _ticket = null;
    _stage = ActionStage.revoked;
    old?.discard();
  }

  Future<void> review(AssistantAction input) async {
    if (!editable) return;
    cancel();
    if (!current()) return;
    final epoch = ++_epoch;
    _stage = ActionStage.preparing;
    try {
      final t = await prepare(input);
      if (epoch != _epoch ||
          !current() ||
          !identical(t.input, input) ||
          t._used ||
          !t.valid() ||
          t.summary.trim().isEmpty) {
        t.discard();
        if (_epoch == epoch) _stage = ActionStage.rejected;
        return;
      }
      _ticket = t;
      _stage = ActionStage.preview;
    } catch (_) {
      if (_epoch == epoch) _stage = ActionStage.rejected;
    }
  }

  /// Only the explicit UI confirmation of this exact preview may call here.
  Future<void> confirm(
    PreparedAction ticket, {
    required bool warningsAccepted,
  }) async {
    if (!current() ||
        _stage != ActionStage.preview ||
        !identical(_ticket, ticket) ||
        ticket._used ||
        (!warningsAccepted && ticket.warnings.isNotEmpty)) {
      return;
    }
    if (!ticket.valid()) {
      cancel();
      return;
    }
    final epoch = ++_epoch;
    _stage = ActionStage.submitting;
    _ticket = null;
    ticket._used = true;
    try {
      final ok = await ticket._submit();
      if (epoch == _epoch && current()) {
        _stage = ok ? ActionStage.applied : ActionStage.unknown;
      }
    } on NotSubmitted {
      if (epoch == _epoch && current()) _stage = ActionStage.rejected;
    } catch (_) {
      if (epoch == _epoch && current()) _stage = ActionStage.unknown;
    }
  }
}
