import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/auth/domain/auth_models.dart';

enum AuthErrorOperation { general, signUp }

abstract final class SafeErrorMapper {
  static const connectionMessage =
      'We could not connect. Check your connection and try again.';
  static const serverMessage =
      "We couldn't complete your request right now. Please try again later.";
  static const signUpServerMessage =
      "We couldn't create your account right now. Please try again later.";
  static const signInTimeoutMessage =
      'Sign in timed out. Check your connection and try again.';

  static AuthFailure auth(
    Object error, {
    AuthErrorOperation operation = AuthErrorOperation.general,
  }) {
    if (error is AuthFailure) return error;
    if (error is TimeoutException) {
      return const AuthFailure(signInTimeoutMessage);
    }
    if (error is AuthException) {
      final statusCode = int.tryParse(error.statusCode ?? '');
      final code = error.code?.toLowerCase();

      if (statusCode != null && statusCode >= 500 ||
          code == 'unexpected_failure') {
        return _serverFailure(operation);
      }
      if (error is AuthRetryableFetchException && error.statusCode == null) {
        return const AuthFailure(connectionMessage);
      }

      final lower = error.message.toLowerCase();
      if (code == 'email_not_confirmed' ||
          lower.contains('email not confirmed')) {
        return const AuthFailure(
          'Confirm your email before signing in.',
          emailUnconfirmed: true,
        );
      }
      if (code == 'invalid_credentials' ||
          lower.contains('invalid login') ||
          lower.contains('invalid credentials')) {
        return const AuthFailure('Email or password is incorrect.');
      }
      if (code == 'otp_expired' ||
          code == 'flow_state_expired' ||
          code == 'flow_state_not_found' ||
          lower.contains('expired') ||
          lower.contains('invalid') && lower.contains('token')) {
        return const AuthFailure(
          'That code is invalid or expired. Request a new code.',
        );
      }
      if (statusCode == 429 ||
          code == 'over_request_rate_limit' ||
          code == 'over_email_send_rate_limit' ||
          code == 'over_sms_send_rate_limit' ||
          lower.contains('rate') ||
          lower.contains('too many')) {
        return const AuthFailure(
          'Too many attempts. Please wait and try again.',
        );
      }
      if (error is AuthWeakPasswordException || code == 'weak_password') {
        return const AuthFailure('Choose a stronger password and try again.');
      }
      if (code == 'user_already_exists' ||
          code == 'email_exists' ||
          code == 'identity_already_exists') {
        return const AuthFailure(
          "We couldn't create your account. Check your details and try again.",
        );
      }
    }
    return _serverFailure(operation);
  }

  static AuthFailure _serverFailure(AuthErrorOperation operation) =>
      AuthFailure(
        operation == AuthErrorOperation.signUp
            ? signUpServerMessage
            : serverMessage,
      );

  static String persistence(Object error) =>
      'Your account is confirmed, but your plan could not be saved. Please retry.';
}
