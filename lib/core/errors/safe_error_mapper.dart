import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/auth/domain/auth_models.dart';

enum AuthErrorOperation { general, signUp }

abstract final class SafeErrorMapper {
  static const connectionMessage =
      'Không thể kết nối. Hãy kiểm tra mạng và thử lại.';
  static const serverMessage = 'Chưa thể xử lý yêu cầu. Vui lòng thử lại sau.';
  static const signUpServerMessage =
      'Chưa thể tạo tài khoản. Vui lòng thử lại sau.';
  static const signInTimeoutMessage =
      'Đăng nhập quá thời gian chờ. Hãy kiểm tra mạng và thử lại.';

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
          'Hãy xác nhận email trước khi đăng nhập.',
          emailUnconfirmed: true,
        );
      }
      if (code == 'invalid_credentials' ||
          lower.contains('invalid login') ||
          lower.contains('invalid credentials')) {
        return const AuthFailure('Email hoặc mật khẩu không đúng.');
      }
      if (code == 'otp_expired' ||
          code == 'flow_state_expired' ||
          code == 'flow_state_not_found' ||
          lower.contains('expired') ||
          lower.contains('invalid') && lower.contains('token')) {
        return const AuthFailure(
          'Mã không hợp lệ hoặc đã hết hạn. Hãy yêu cầu mã mới.',
        );
      }
      if (statusCode == 429 ||
          code == 'over_request_rate_limit' ||
          code == 'over_email_send_rate_limit' ||
          code == 'over_sms_send_rate_limit' ||
          lower.contains('rate') ||
          lower.contains('too many')) {
        return const AuthFailure(
          'Bạn đã thử quá nhiều lần. Vui lòng đợi rồi thử lại.',
        );
      }
      if (error is AuthWeakPasswordException || code == 'weak_password') {
        return const AuthFailure('Hãy chọn mật khẩu mạnh hơn rồi thử lại.');
      }
      if (code == 'user_already_exists' ||
          code == 'email_exists' ||
          code == 'identity_already_exists') {
        return const AuthFailure(
          'Không tạo được tài khoản. Hãy kiểm tra thông tin và thử lại.',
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
      'Tài khoản đã được xác nhận nhưng chưa lưu được kế hoạch. Hãy thử lại.';
}
