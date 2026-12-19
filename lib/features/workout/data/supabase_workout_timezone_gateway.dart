import 'dart:async';
import 'dart:math';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/supabase_config.dart';
import '../application/workout_session_controller.dart';
import '../application/workout_calendar.dart';
import 'supabase_workout_host_context_loader.dart';
import 'supabase_workout_session_source.dart';
import 'workout_load_trace.dart';

// Bind only the two read-only RPCs in this startup call chain. No global
// client or credentials, no sharing with a concurrent session or settings save.
final _bindingKey = Object();
typedef _BindingTransport = ({
  WorkoutSessionLease lease,
  String url,
  http.Client client,
});

Future<WorkoutTimezoneBinding> withWorkoutBindingTransport(
  WorkoutSessionLease lease,
  String url,
  http.Client client,
  Future<WorkoutTimezoneBinding> Function() read,
) => runZoned(
  read,
  zoneValues: {_bindingKey: (lease: lease, url: url, client: client)},
);

http.Client? _startupClient(WorkoutSessionLease lease, String url) {
  final scoped = Zone.current[_bindingKey] as _BindingTransport?;
  return scoped != null && identical(scoped.lease, lease) && scoped.url == url
      ? scoped.client
      : null;
}

final class WorkoutTimezonePreference {
  const WorkoutTimezonePreference({
    required this.identity,
    required this.timezoneIana,
    required this.version,
    required this.updatedAt,
  });
  final WorkoutIdentity identity;
  final String? timezoneIana;
  final int version;
  final DateTime? updatedAt;
  bool get configured => timezoneIana != null;
}

enum WorkoutTimezoneFailureReason {
  unavailable,
  notConfigured,
  conflict,
  rejected,
  sessionChanged,
  uncertain,
}

final class WorkoutTimezoneFailure implements Exception {
  const WorkoutTimezoneFailure(this.reason, {this.mayHaveWritten = false});
  final WorkoutTimezoneFailureReason reason;
  final bool mayHaveWritten;
  @override
  String toString() =>
      'Chưa xác nhận được múi giờ mặc định. Hãy tải lại trước khi thử lưu tiếp.';
}

/// Account-default RPC adapter. Save is for an explicit settings Save action,
/// never automatic setup or Workout confirmation execution. An uncertain write
/// must be reconciled by a fresh read; this adapter NEVER retries a mutation.
abstract interface class WorkoutTimezoneGateway {
  Future<WorkoutTimezonePreference> read(WorkoutSessionLease lease);
  Future<WorkoutTimezoneBinding> readBinding(WorkoutSessionLease lease);
  Future<WorkoutTimezonePreference> save(
    WorkoutSessionLease lease, {
    required WorkoutTimezonePreference previous,
    required String timezoneIana,
  });
}

final class SupabaseWorkoutTimezoneGateway
    implements WorkoutTimezoneGateway, WorkoutCalendarGateway {
  SupabaseWorkoutTimezoneGateway({
    required SupabaseConfig config,
    this.requestTimeout = const Duration(seconds: 5),
    Duration? readTimeout,
  }) : readTimeout = readTimeout ?? requestTimeout,
       _url = _endpoint(config, false),
       _key = config.normalizedPublishableKey;

  @visibleForTesting
  SupabaseWorkoutTimezoneGateway.forTesting({
    required SupabaseConfig config,
    this.requestTimeout = const Duration(seconds: 5),
    Duration? readTimeout,
  }) : readTimeout = readTimeout ?? requestTimeout,
       _url = _endpoint(config, true),
       _key = config.normalizedPublishableKey;

  final String _url, _key;
  final Duration requestTimeout;
  final Duration readTimeout;

  @override
  Future<WorkoutCalendarSample> readCalendar(
    WorkoutSessionLease lease,
    String timezoneIana,
  ) async {
    // Calendar RPC is read-only. Retry only one transport timeout, never an
    // HTTP rejection, invalid witness, identity change or a settings/save RPC.
    for (var attempt = 0; attempt < 2; attempt++) {
      PostgrestClient? client;
      try {
        _require(lease);
        if (!_zoneShape(timezoneIana)) throw const WorkoutCalendarFailure();
        client = _client(lease, startupRead: true);
        final random = Random.secure();
        final bytes = List.generate(16, (_) => random.nextInt(256));
        bytes[6] = (bytes[6] & 15) | 64;
        bytes[8] = (bytes[8] & 63) | 128;
        final hex = bytes
            .map((v) => v.toRadixString(16).padLeft(2, '0'))
            .join();
        final nonce =
            '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
        final data = await client.rpc(
          'read_workout_calendar',
          params: {'p_timezone_iana': timezoneIana, 'p_request_nonce': nonce},
        );
        _require(lease);
        return WorkoutCalendarSample.decode(
          data,
          lease,
          timezoneIana,
          requestNonce: nonce,
        );
      } on TimeoutException {
        const trace = WorkoutLoadTrace();
        trace.emit(WorkoutLoadStep.calendarRead, WorkoutLoadOutcome.timeout);
        if (attempt != 0 || !lease.isCurrent) {
          throw const WorkoutCalendarFailure();
        }
        trace.emit(WorkoutLoadStep.calendarRead, WorkoutLoadOutcome.retrying);
      } catch (_) {
        throw const WorkoutCalendarFailure();
      } finally {
        await client?.dispose();
      }
    }
    throw const WorkoutCalendarFailure();
  }

  static String _endpoint(SupabaseConfig config, bool test) {
    final uri = Uri.tryParse(config.normalizedUrl);
    final validKey = SupabaseConfig(
      url: 'https://validation.invalid',
      publishableKey: config.normalizedPublishableKey,
    ).isValid;
    final validUrl =
        uri != null &&
        (uri.scheme == 'https' ||
            (test &&
                uri.scheme == 'http' &&
                {'127.0.0.1', '::1'}.contains(uri.host)));
    if (!validKey ||
        !validUrl ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      throw const WorkoutTimezoneFailure(WorkoutTimezoneFailureReason.rejected);
    }
    return uri.replace(path: '/rest/v1').toString();
  }

  PostgrestClient _client(
    WorkoutSessionLease lease, {
    Duration? limit,
    bool startupRead = false,
  }) => PostgrestClient(
    _url,
    httpClient: startupRead ? _startupClient(lease, _url) : null,
    headers: {'apikey': _key, 'Authorization': 'Bearer ${lease.accessToken}'},
    requestTimeout: limit ?? requestTimeout,
    retryEnabled: false,
  );

  @override
  Future<WorkoutTimezonePreference> read(WorkoutSessionLease lease) async {
    PostgrestClient? client;
    try {
      _require(lease);
      client = _client(lease, limit: readTimeout, startupRead: true);
      final data = await const WorkoutLoadTrace().run(
        WorkoutLoadStep.timezoneRead,
        () => client!.rpc('read_workout_timezone'),
      );
      _require(lease);
      return _parse(data, lease);
    } on WorkoutTimezoneFailure {
      rethrow;
    } catch (_) {
      throw const WorkoutTimezoneFailure(
        WorkoutTimezoneFailureReason.unavailable,
      );
    } finally {
      await client?.dispose();
    }
  }

  /// Pass this method as context adapter's timezoneForLease callback. Missing
  /// preference stays unconfigured; no device/UTC/Vietnam default is invented.
  @override
  Future<WorkoutTimezoneBinding> readBinding(WorkoutSessionLease lease) async {
    final pref = await read(lease);
    if (!pref.configured) {
      throw const WorkoutTimezoneFailure(
        WorkoutTimezoneFailureReason.notConfigured,
      );
    }
    return WorkoutTimezoneBinding(
      identity: lease.identity,
      timezoneIana: pref.timezoneIana!,
    );
  }

  @override
  Future<WorkoutTimezonePreference> save(
    WorkoutSessionLease lease, {
    required WorkoutTimezonePreference previous,
    required String timezoneIana,
  }) async {
    PostgrestClient? client;
    var dispatched = false;
    try {
      _require(lease);
      if (!identical(previous.identity, lease.identity) ||
          previous.version < 0 ||
          previous.version > 2147483647 ||
          ((previous.version == 0) != (previous.timezoneIana == null)) ||
          !_zoneShape(timezoneIana)) {
        throw const WorkoutTimezoneFailure(
          WorkoutTimezoneFailureReason.rejected,
        );
      }
      client = _client(lease);
      dispatched = true;
      final data = await client.rpc(
        'set_workout_timezone',
        params: {
          'p_timezone_iana': timezoneIana,
          'p_expected_version': previous.version,
        },
      );
      _require(lease, mayHaveWritten: true);
      final saved = _parse(data, lease);
      final expected = previous.timezoneIana == timezoneIana
          ? previous.version
          : previous.version + 1;
      if (saved.timezoneIana != timezoneIana || saved.version != expected) {
        throw const WorkoutTimezoneFailure(
          WorkoutTimezoneFailureReason.uncertain,
          mayHaveWritten: true,
        );
      }
      return saved;
    } on WorkoutTimezoneFailure catch (error) {
      if (dispatched && !error.mayHaveWritten) {
        throw const WorkoutTimezoneFailure(
          WorkoutTimezoneFailureReason.uncertain,
          mayHaveWritten: true,
        );
      }
      rethrow;
    } on PostgrestException catch (error) {
      if (error.code == '40001') {
        throw const WorkoutTimezoneFailure(
          WorkoutTimezoneFailureReason.conflict,
        );
      }
      if ({
        '22023',
        '22003',
        '42501',
        '28000',
        'PGRST202',
      }.contains(error.code)) {
        throw const WorkoutTimezoneFailure(
          WorkoutTimezoneFailureReason.rejected,
        );
      }
      throw WorkoutTimezoneFailure(
        dispatched
            ? WorkoutTimezoneFailureReason.uncertain
            : WorkoutTimezoneFailureReason.unavailable,
        mayHaveWritten: dispatched,
      );
    } catch (_) {
      throw WorkoutTimezoneFailure(
        dispatched
            ? WorkoutTimezoneFailureReason.uncertain
            : WorkoutTimezoneFailureReason.unavailable,
        mayHaveWritten: dispatched,
      );
    } finally {
      await client?.dispose();
    }
  }

  static void _require(
    WorkoutSessionLease lease, {
    bool mayHaveWritten = false,
  }) {
    if (!lease.isCurrent) {
      throw WorkoutTimezoneFailure(
        WorkoutTimezoneFailureReason.sessionChanged,
        mayHaveWritten: mayHaveWritten,
      );
    }
  }

  static bool _zoneShape(String zone) =>
      zone.isNotEmpty &&
      zone == zone.trim() &&
      zone.length <= 160 &&
      (zone == 'UTC' ||
          RegExp(r'^[A-Za-z_]+(/[A-Za-z0-9_+.-]+)+$').hasMatch(zone)) &&
      !zone.startsWith('posix/') &&
      !zone.startsWith('right/');

  static WorkoutTimezonePreference _parse(
    Object? data,
    WorkoutSessionLease lease,
  ) {
    if (data is! Map<String, dynamic> ||
        data['owner_id'] != lease.identity.ownerId) {
      throw const WorkoutTimezoneFailure(
        WorkoutTimezoneFailureReason.unavailable,
      );
    }
    final version = data['version'],
        zone = data['timezone_iana'],
        updated = data['updated_at'];
    if (version is! int ||
        version < 0 ||
        version > 2147483647 ||
        (version == 0
            ? (zone != null || updated != null)
            : (zone is! String ||
                  !_zoneShape(zone) ||
                  updated is! String ||
                  DateTime.tryParse(updated) == null))) {
      throw const WorkoutTimezoneFailure(
        WorkoutTimezoneFailureReason.unavailable,
      );
    }
    return WorkoutTimezonePreference(
      identity: lease.identity,
      timezoneIana: zone as String?,
      version: version,
      updatedAt: updated == null
          ? null
          : DateTime.parse(updated as String).toUtc(),
    );
  }
}
