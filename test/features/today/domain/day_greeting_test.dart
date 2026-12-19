import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/today/domain/day_greeting.dart';

void main() {
  test('uses morning through the 11:59 boundary', () {
    expect(
      dayGreeting(localTime: DateTime(2026, 9, 12, 0), nickname: 'Mina'),
      'Chào buổi sáng, Mina!',
    );
    expect(
      dayGreeting(localTime: DateTime(2026, 9, 12, 11, 59), nickname: 'Mina'),
      'Chào buổi sáng, Mina!',
    );
  });

  test('uses afternoon from 12:00 through 16:59', () {
    expect(
      dayGreeting(localTime: DateTime(2026, 9, 12, 12), nickname: 'Mina'),
      'Chào buổi chiều, Mina!',
    );
    expect(
      dayGreeting(localTime: DateTime(2026, 9, 12, 16, 59), nickname: 'Mina'),
      'Chào buổi chiều, Mina!',
    );
  });

  test('uses evening from 17:00 onward', () {
    expect(
      dayGreeting(localTime: DateTime(2026, 9, 12, 17), nickname: 'Mina'),
      'Chào buổi tối, Mina!',
    );
    expect(
      dayGreeting(localTime: DateTime(2026, 9, 12, 23, 59), nickname: 'Mina'),
      'Chào buổi tối, Mina!',
    );
  });

  test('never renders null or blank nickname text', () {
    for (final nickname in <String?>[null, '', '   ', 'A']) {
      final greeting = dayGreeting(
        localTime: DateTime(2026, 9, 12, 9),
        nickname: nickname,
      );
      expect(greeting, 'Xin chào!');
      expect(greeting, isNot(contains('null')));
    }
  });
}
