abstract final class NicknameValidator {
  static const minimumLength = 2;
  static const maximumLength = 24;

  static String normalize(String value) => value.trim();

  static String? validate(String? value) {
    final nickname = normalize(value ?? '');
    final length = nickname.runes.length;
    if (nickname.isEmpty) return 'Hãy nhập tên hiển thị.';
    if (length < minimumLength) {
      return 'Tên cần ít nhất $minimumLength ký tự.';
    }
    if (length > maximumLength) {
      return 'Tên không được quá $maximumLength ký tự.';
    }
    return null;
  }

  static bool isValid(String? value) => validate(value) == null;
}
