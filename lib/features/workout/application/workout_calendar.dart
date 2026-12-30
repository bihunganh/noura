import '../data/supabase_workout_session_source.dart';
import 'workout_session_controller.dart';
import '../domain/workout.dart';

final class WorkoutCalendarFailure implements Exception {
  const WorkoutCalendarFailure();
  @override
  String toString() => 'Chưa xác thực được ngày theo múi giờ. Hãy tải lại.';
}

final class WorkoutCalendarSample {
  const WorkoutCalendarSample({
    required this.identity,
    required this.timezoneIana,
    required this.today,
    required this.issuedAt,
    required this.validUntil,
  });
  final WorkoutIdentity identity;
  final String timezoneIana;
  final WorkoutDate today;
  final DateTime issuedAt, validUntil;

  factory WorkoutCalendarSample.decode(
    Object? value,
    WorkoutSessionLease lease,
    String zone, {
    required String requestNonce,
  }) {
    if (value is! Map<String, dynamic> ||
        value['protocol_version'] != 'noura-workout-calendar-v1' ||
        value['request_nonce'] != requestNonce ||
        value['owner_id'] != lease.identity.ownerId ||
        value['timezone_iana'] != zone ||
        value['today'] is! String) {
      throw const WorkoutCalendarFailure();
    }
    DateTime utc(Object? v) {
      if (v is! String || !(v.endsWith('Z') || v.endsWith('+00:00'))) {
        throw const WorkoutCalendarFailure();
      }
      final date = DateTime.tryParse(v);
      if (date == null || !date.isUtc) throw const WorkoutCalendarFailure();
      return date;
    }

    final issued = utc(value['issued_at']), until = utc(value['valid_until']);
    final duration = until.difference(issued);
    if (duration <= Duration.zero || duration > const Duration(minutes: 5)) {
      throw const WorkoutCalendarFailure();
    }
    return WorkoutCalendarSample(
      identity: lease.identity,
      timezoneIana: zone,
      today: WorkoutDate.parse(value['today'] as String),
      issuedAt: issued,
      validUntil: until,
    );
  }
}

abstract interface class WorkoutCalendarGateway {
  Future<WorkoutCalendarSample> readCalendar(
    WorkoutSessionLease lease,
    String timezoneIana,
  );
}
