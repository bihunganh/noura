import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../auth/domain/auth_models.dart';
import 'progress_controller.dart';

/// A lifecycle signal, never credentials or backend authorization.
abstract interface class ProgressHostSessionSource implements Listenable {
  ProgressSessionScope? get scope;
}

/// Reconciles the app's completed profile with the actual SDK session.
/// Owns listeners only. Controller, auth notifier and source remain caller-owned.
final class ProgressHostBinding {
  ProgressHostBinding({
    required this.controller,
    required this.auth,
    this.source,
  }) {
    auth.addListener(_changed);
    source?.addListener(_changed);
    _changed();
  }

  final ProgressController controller;
  final ValueListenable<AuthSessionState> auth;
  final ProgressHostSessionSource? source;
  ProgressSessionScope? _bound;
  String? _presentationOwner;
  bool _initialized = false, _disposed = false;
  int _generation = 0;

  String? get _eligibleOwner {
    final state = auth.value;
    final owner = state.userId;
    return state.status == AuthStatus.signedInComplete &&
            owner != null &&
            owner.trim().isNotEmpty
        ? owner
        : null;
  }

  void _changed() {
    if (_disposed) return;
    ProgressSessionScope? next;
    final owner = _eligibleOwner;
    try {
      if (owner != null && source != null) {
        final sdk = source!.scope;
        if (sdk != null && sdk.ownerId == owner && sdk.isCurrent()) next = sdk;
      } else if (owner != null && controller.gateway == null) {
        // Presentation-only identity for the disconnected screen. It is never
        // supplied to a gateway and cannot substitute for an SDK lease.
        if (_presentationOwner == owner && _bound != null) {
          next = _bound;
        } else {
          final generation = _generation + 1;
          next = ProgressSessionScope(
            ownerId: owner,
            isCurrent: () =>
                !_disposed &&
                _generation == generation &&
                _eligibleOwner == owner,
          );
        }
      }
    } catch (_) {
      next = null;
    }
    if (_initialized && identical(next, _bound)) return;
    _initialized = true;
    _generation++;
    _bound = next;
    _presentationOwner = source == null ? owner : null;
    // bind clears previous snapshots/forms synchronously, before async loading.
    unawaited(controller.bind(next).catchError((Object _) {}));
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _generation++;
    auth.removeListener(_changed);
    source?.removeListener(_changed);
    unawaited(controller.bind(null).catchError((Object _) {}));
  }
}
