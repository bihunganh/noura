import '../../profile/domain/nickname_validator.dart';

String dayGreeting({required DateTime localTime, required String? nickname}) {
  if (!NicknameValidator.isValid(nickname)) return 'Xin chào!';
  final period = switch (localTime.hour) {
    < 12 => 'Chào buổi sáng',
    < 17 => 'Chào buổi chiều',
    _ => 'Chào buổi tối',
  };
  return '$period, ${NicknameValidator.normalize(nickname!)}!';
}
