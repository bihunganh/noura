import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/errors/safe_error_mapper.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('SafeErrorMapper.auth', () {
    test('maps a pre-response transport failure to connection copy', () {
      final failure = SafeErrorMapper.auth(
        AuthRetryableFetchException(
          message: 'ClientException: Failed to fetch',
        ),
      );

      expect(failure.message, SafeErrorMapper.connectionMessage);
    });

    test('maps an Auth HTTP 500 to safe signup server copy', () {
      final failure = SafeErrorMapper.auth(
        AuthRetryableFetchException(
          message: 'tls: first record does not look like a TLS handshake',
          statusCode: '500',
        ),
        operation: AuthErrorOperation.signUp,
      );

      expect(failure.message, SafeErrorMapper.signUpServerMessage);
      expect(failure.message, isNot(SafeErrorMapper.connectionMessage));
      expect(failure.message, isNot(contains('TLS')));
      expect(failure.message, isNot(contains('smtp')));
    });

    test('maps unexpected_failure to safe server copy before message text', () {
      final failure = SafeErrorMapper.auth(
        const AuthApiException(
          '535 5.7.0 Invalid credentials',
          statusCode: '500',
          code: 'unexpected_failure',
        ),
        operation: AuthErrorOperation.signUp,
      );

      expect(failure.message, SafeErrorMapper.signUpServerMessage);
      expect(failure.message, isNot(contains('535')));
      expect(failure.message, isNot(contains('credentials')));
    });

    test('preserves invalid credential mapping', () {
      final failure = SafeErrorMapper.auth(
        const AuthApiException(
          'Invalid login credentials',
          statusCode: '400',
          code: 'invalid_credentials',
        ),
      );

      expect(failure.message, 'Email hoặc mật khẩu không đúng.');
    });

    test('preserves unconfirmed email mapping and recovery flag', () {
      final failure = SafeErrorMapper.auth(
        const AuthApiException(
          'Email not confirmed',
          statusCode: '400',
          code: 'email_not_confirmed',
        ),
      );

      expect(failure.message, 'Hãy xác nhận email trước khi đăng nhập.');
      expect(failure.emailUnconfirmed, isTrue);
    });

    test('preserves invalid or expired OTP mapping', () {
      final failure = SafeErrorMapper.auth(
        const AuthApiException(
          'Token has expired or is invalid',
          statusCode: '403',
          code: 'otp_expired',
        ),
      );

      expect(
        failure.message,
        'Mã không hợp lệ hoặc đã hết hạn. Hãy yêu cầu mã mới.',
      );
    });

    test('preserves rate-limit mapping', () {
      final failure = SafeErrorMapper.auth(
        const AuthApiException(
          'Email rate limit exceeded',
          statusCode: '429',
          code: 'over_email_send_rate_limit',
        ),
      );

      expect(
        failure.message,
        'Bạn đã thử quá nhiều lần. Vui lòng đợi rồi thử lại.',
      );
    });

    test('maps HTTP 429 structurally without relying on raw message text', () {
      final failure = SafeErrorMapper.auth(
        const AuthApiException('Request rejected', statusCode: '429'),
      );

      expect(
        failure.message,
        'Bạn đã thử quá nhiều lần. Vui lòng đợi rồi thử lại.',
      );
    });

    test('preserves weak-password mapping', () {
      final failure = SafeErrorMapper.auth(
        AuthWeakPasswordException(
          message: 'Password should contain more character classes',
          statusCode: '422',
          reasons: const ['characters'],
        ),
      );

      expect(failure.message, 'Hãy chọn mật khẩu mạnh hơn rồi thử lại.');
    });

    test('keeps already-registered signup behavior non-enumerating', () {
      final failure = SafeErrorMapper.auth(
        const AuthApiException(
          'A user with this email address has already been registered',
          statusCode: '422',
          code: 'user_already_exists',
        ),
        operation: AuthErrorOperation.signUp,
      );

      expect(
        failure.message,
        'Không tạo được tài khoản. Hãy kiểm tra thông tin và thử lại.',
      );
      expect(failure.message, isNot(contains('registered')));
    });
  });
}
