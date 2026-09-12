abstract final class NicknameValidator {
  static const minimumLength = 2;
  static const maximumLength = 24;

  static String normalize(String value) => value.trim();

  static String? validate(String? value) {
    final nickname = normalize(value ?? '');
    final length = nickname.runes.length;
    if (nickname.isEmpty) return 'Nickname is required.';
    if (length < minimumLength) {
      return 'Nickname must be at least $minimumLength characters.';
    }
    if (length > maximumLength) {
      return 'Nickname must be $maximumLength characters or fewer.';
    }
    return null;
  }

  static bool isValid(String? value) => validate(value) == null;
}
