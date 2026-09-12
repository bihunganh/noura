import '../../profile/domain/nickname_validator.dart';

String dayGreeting({required DateTime localTime, required String? nickname}) {
  if (!NicknameValidator.isValid(nickname)) return 'Welcome!';
  final period = switch (localTime.hour) {
    < 12 => 'Good morning',
    < 17 => 'Good afternoon',
    _ => 'Good evening',
  };
  return '$period, ${NicknameValidator.normalize(nickname!)}!';
}
