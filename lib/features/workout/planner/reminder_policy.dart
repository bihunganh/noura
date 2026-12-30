import 'calendar_engine.dart';

const pastTrainingReminder = 'Đã qua giờ nhắc theo lịch.';

String? reminderProblem(
  CalendarSlot slot,
  Map<String, dynamic> settings,
  DateTime now,
) {
  if (!slot.planned || (slot.reminderMinutes ?? -1) < 0) return null;
  if (settings['enabled'] == false) return 'Nhắc tập đang tắt trong cài đặt.';
  final times = trainingTimes(slot, settings).where((v) => v.$1.isAfter(now));
  if (times.isEmpty) return pastTrainingReminder;
  if (times.every((v) => trainingQuiet(v.$1, settings))) {
    return 'Các mốc nhắc còn lại nằm trong giờ yên lặng.';
  }
  return null;
}

bool trainingQuiet(DateTime time, Map<String, dynamic> settings) {
  final start = settings['quietStart'] as int? ?? 22;
  final end = settings['quietEnd'] as int? ?? 7;
  final h = time.hour;
  return start < end
      ? h >= start && h < end
      : start > end && (h >= start || h < end);
}

Iterable<(DateTime, String)> trainingTimes(
  CalendarSlot slot,
  Map<String, dynamic> settings,
) sync* {
  final m = slot.reminderMinutes;
  if (!slot.planned || m == null || m < 0 || settings['enabled'] == false) {
    return;
  }
  if (m > 0) yield (slot.at.subtract(Duration(minutes: m)), 'before');
  if (settings['onTime'] != false || m == 0) yield (slot.at, 'start');
  if (settings['after'] == true) {
    yield (slot.at.add(const Duration(hours: 2)), 'after');
  }
}
