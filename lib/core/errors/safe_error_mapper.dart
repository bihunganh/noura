import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/auth/domain/auth_models.dart';

abstract final class SafeErrorMapper {
  static AuthFailure auth(Object error) {
    if (error is AuthFailure) return error;
    if (error is AuthException) {
      final lower = error.message.toLowerCase();
      if (lower.contains('email not confirmed')) {
        return const AuthFailure(
          'Confirm your email before signing in.',
          emailUnconfirmed: true,
        );
      }
      if (lower.contains('invalid login') ||
          lower.contains('invalid credentials')) {
        return const AuthFailure('Email or password is incorrect.');
      }
      if (lower.contains('expired') ||
          lower.contains('invalid') && lower.contains('token')) {
        return const AuthFailure(
          'That code is invalid or expired. Request a new code.',
        );
      }
      if (lower.contains('rate') || lower.contains('too many')) {
        return const AuthFailure(
          'Too many attempts. Please wait and try again.',
        );
      }
    }
    return const AuthFailure(
      'We could not connect. Check your connection and try again.',
    );
  }

  static String persistence(Object error) =>
      'Your account is confirmed, but your plan could not be saved. Please retry.';
}
