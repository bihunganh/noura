import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/auth_models.dart';

/// A callback can start with no session but finish after an email login.
/// Guard the entire operation, including the SDK's asynchronous session write.
final class SessionTransition {
  static final _byClient = Expando<SessionTransition>();

  static SessionTransition of(GoTrueClient auth) =>
      _byClient[auth] ??= SessionTransition();

  Future<void>? _active;
  Future<void>? _logout;

  Future<T> enter<T>(Future<T> Function() operation) async {
    if (_active != null || _logout != null) {
      throw const AuthFailure(
        'Một yêu cầu đăng nhập đang được xử lý. Vui lòng thử lại sau.',
      );
    }
    final done = Completer<void>();
    _active = done.future;
    try {
      return await operation();
    } finally {
      _active = null;
      done.complete();
    }
  }

  Future<void> signOut(GoTrueClient auth) =>
      _logout ??= _finish(auth).whenComplete(() => _logout = null);

  Future<void> _finish(GoTrueClient auth) async {
    await _active;
    await auth.signOut();
  }
}
