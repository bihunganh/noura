import '../../progress/domain/progress.dart';
import '../data/module_review_source.dart';
import '../domain/progress_review.dart';
import 'review_controller.dart';

/// Supplied by the integration host after session/profile eligibility is verified.
/// No SDK credentials; this class does not authenticate the owner.
final class ReviewHostSession {
  ReviewHostSession({required this.ownerId, required this.isCurrent}) {
    progressIdentifier(ownerId);
  }
  final String ownerId;
  final bool Function() isCurrent;
}

/// Opaque tickets: late session/phase resolutions cannot revive an old epoch.
final class ReviewSessionChange {
  ReviewSessionChange._();
}

final class ReviewPhaseChange {
  ReviewPhaseChange._(this.ownerId, this._epoch, this._session);
  final String ownerId;
  final Object _epoch;
  final ReviewHostSession _session;
}

/// Host event bridge only; no providers, Auth, network or automatic reads.
/// The host owns controller. Dispose this bridge BEFORE disposing controller.
final class ReviewSessionPhaseBridge {
  ReviewSessionPhaseBridge(this.controller);
  final ReviewController controller;
  ReviewHostSession? _session;
  ReviewSessionChange? _sessionChange;
  ReviewPhaseChange? _phaseChange;
  ReviewSelection? _approved;
  Object _epoch = Object();
  bool _disposed = false;

  static bool _current(ReviewHostSession? session) {
    try {
      return session != null && session.isCurrent();
    } catch (_) {
      return false;
    }
  }

  /// Once observed invalid, this binding cannot revive without a fresh host bind.
  /// Recheck after the callback: a reentrant event may already own newer data.
  bool _sessionCurrent(ReviewHostSession? session, Object epoch) {
    bool bound() =>
        !_disposed &&
        session != null &&
        identical(_session, session) &&
        identical(_epoch, epoch);
    if (!bound()) return false;
    final current = _current(session);
    if (!bound()) return false;
    if (!current) {
      _session = null;
      _advance();
      controller.clear();
    }
    return current;
  }

  void _advance() {
    _epoch = Object();
    _approved = null;
    _phaseChange = null;
    _sessionChange = null;
  }

  /// Call immediately on the RAW session event, before awaiting profile/source.
  /// For signout, complete this ticket with null (or just leave it locked).
  ReviewSessionChange? beginSessionChange() {
    if (_disposed) return null;
    _advance();
    _session = null;
    final ticket = ReviewSessionChange._();
    _sessionChange = ticket;
    controller.clear();
    return ticket;
  }

  bool completeSessionChange(
    ReviewSessionChange ticket,
    ReviewHostSession? session,
  ) {
    if (_disposed || !identical(_sessionChange, ticket)) return false;
    final usable = session == null || _current(session);
    // A callback must not overwrite a newer event, even if it is reentrant.
    if (_disposed || !identical(_sessionChange, ticket)) return false;
    _sessionChange = null;
    _session = usable ? session : null;
    return usable;
  }

  /// Convenience for already-resolved session changes, including A→A.
  bool bindSession(ReviewHostSession? session) {
    final ticket = beginSessionChange();
    return ticket != null && completeSessionChange(ticket, session);
  }

  /// Start BEFORE awaiting M3.selectPhase/range loading. A ticket is not data.
  ReviewPhaseChange? beginPhaseChange() {
    if (_disposed) return null;
    final session = _session;
    final epoch = _epoch;
    // A null session keeps an in-flight profile ticket locked but intact.
    if (!_sessionCurrent(session, epoch)) return null;
    _advance();
    final ticket = ReviewPhaseChange._(session!.ownerId, _epoch, session);
    _phaseChange = ticket;
    controller.clear();
    return ticket;
  }

  bool _phaseBound(ReviewPhaseChange ticket) =>
      !_disposed &&
      identical(_phaseChange, ticket) &&
      identical(_epoch, ticket._epoch) &&
      identical(_session, ticket._session);

  bool _phaseCurrent(ReviewPhaseChange ticket) =>
      _phaseBound(ticket) &&
      _sessionCurrent(ticket._session, ticket._epoch) &&
      _phaseBound(ticket);

  /// A failed OLD phase resolution must not clear a newer selection.
  bool cancelPhaseChange(ReviewPhaseChange ticket) {
    if (!_phaseBound(ticket)) return false;
    invalidate();
    return true;
  }

  /// Call only after M3/host confirms the exact phase/version/range/endpoints.
  /// true means this selection is still current, NOT all domains loaded/accepted.
  Future<bool> completePhaseChange(
    ReviewPhaseChange ticket,
    ReviewSelection selection,
  ) async {
    if (!_phaseCurrent(ticket)) return false;
    if (selection.owner != ticket.ownerId) {
      invalidate();
      return false;
    }
    // A ticket is single use; no duplicate late completion.
    _phaseChange = null;
    _approved = selection;
    final epoch = _epoch, session = _session;
    await controller.select(selection);
    bool bound() =>
        !_disposed &&
        identical(_epoch, epoch) &&
        identical(_session, session) &&
        identical(_approved, selection) &&
        identical(controller.currentRequest?.selection, selection);
    return bound() && _sessionCurrent(session, epoch) && bound();
  }

  /// Use when the caller already has a validated selection; refresh uses a new epoch.
  Future<bool> select(ReviewSelection selection) async {
    final ticket = beginPhaseChange();
    return ticket != null && await completePhaseChange(ticket, selection);
  }

  /// Forward ReviewModulePorts.capture here. Binds all three domain reads to the
  /// same approved request/session epoch; no selected-owner trust or credentials.
  ReviewModuleLease capture(ReviewRequest request) {
    final session = _session, epoch = _epoch;
    bool bound() =>
        !_disposed &&
        identical(_epoch, epoch) &&
        identical(_session, session) &&
        request.selection.owner == session?.ownerId &&
        identical(controller.currentRequest, request) &&
        identical(_approved, request.selection);
    bool current() => bound() && _sessionCurrent(session, epoch) && bound();
    if (!current()) throw StateError('Review session/selection unavailable.');
    return ReviewModuleLease(
      request: request,
      owner: session!.ownerId,
      isCurrent: current,
    );
  }

  /// Source/snapshot/phase revocation event: revoke leases and mask rendered data.
  /// Retain the session hint; a fresh selection must recheck its eligibility.
  void invalidate() {
    if (_disposed) return;
    _advance();
    controller.clear();
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _advance();
    _session = null;
    controller.clear();
  }
}
