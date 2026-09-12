import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/profile/domain/nickname_validator.dart';

void main() {
  test('normalizes and accepts a valid trimmed nickname', () {
    expect(NicknameValidator.normalize('  Alex  '), 'Alex');
    expect(NicknameValidator.validate('  Alex  '), isNull);
  });

  test('rejects blank and whitespace-only nicknames', () {
    expect(NicknameValidator.validate(''), 'Nickname is required.');
    expect(NicknameValidator.validate('   \t'), 'Nickname is required.');
  });

  test('rejects one-character nicknames', () {
    expect(
      NicknameValidator.validate('A'),
      'Nickname must be at least 2 characters.',
    );
  });

  test('rejects nicknames longer than 24 Unicode characters', () {
    expect(
      NicknameValidator.validate(List.filled(25, 'a').join()),
      'Nickname must be 24 characters or fewer.',
    );
  });

  test('accepts Unicode display names and normal punctuation', () {
    for (final nickname in ['Nguyễn An', 'Zoë-Marie', '李 小龍', 'O’Connor']) {
      expect(NicknameValidator.validate(nickname), isNull, reason: nickname);
    }
  });
}
