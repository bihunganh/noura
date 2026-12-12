import 'dart:convert';

import '../domain/progress.dart';

const progressServerContract = 'noura-progress-server-v1';

Never progressWireInvalid() =>
    throw const FormatException('Invalid Progress protocol.');

Object? progressDecodeJson(String text) {
  try {
    return jsonDecode(text);
  } catch (_) {
    // jsonDecode's FormatException can embed the original personal payload.
    progressWireInvalid();
  }
}

Map<String, dynamic> progressWireMap(Object? value) {
  if (value is! Map<String, dynamic>) progressWireInvalid();
  return value;
}

void progressWireKeys(
  Map<String, dynamic> value,
  List<String> required, [
  List<String>? allowed,
]) {
  if (required.any((k) => !value.containsKey(k)) ||
      value.keys.any((k) => !(allowed ?? required).contains(k))) {
    progressWireInvalid();
  }
}

String progressWireText(Object? value) {
  if (value is! String) progressWireInvalid();
  return value;
}

String progressWireUuid(Object? value) {
  final text = progressWireText(value);
  if (!RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$').hasMatch(text)) {
    progressWireInvalid();
  }
  return text;
}

int progressWireVersion(Object? value, {bool zero = false}) {
  if (value is! int || value < (zero ? 0 : 1) || value > 2147483647) {
    progressWireInvalid();
  }
  return value;
}

bool progressWireBool(Object? value) {
  if (value is! bool) progressWireInvalid();
  return value;
}

DateTime progressWireTime(Object? value) {
  final text = progressWireText(value);
  if (!RegExp(
    r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{1,6})?(Z|\+00:00)$',
  ).hasMatch(text)) {
    progressWireInvalid();
  }
  final time = DateTime.tryParse(text);
  if (time == null ||
      !time.isUtc ||
      time.toIso8601String().substring(0, 19) != text.substring(0, 19)) {
    progressWireInvalid();
  }
  return time;
}

ProgressValue? progressWireValue(Object? value) {
  if (value == null) return null;
  final text = progressWireText(value);
  if (!RegExp(r'^(0|[1-9]\d{0,3})\.\d{2}$').hasMatch(text)) {
    progressWireInvalid();
  }
  return ProgressValue.parse(text);
}

String progressCanonicalJson(Object? value) {
  Object? sort(Object? v) {
    if (v is Map<String, dynamic>) {
      return {for (final k in v.keys.toList()..sort()) k: sort(v[k])};
    }
    if (v is List) return v.map(sort).toList();
    return v;
  }

  return jsonEncode(sort(value));
}

/// Exact stable bytes for this SDK. Omitted fields and explicit null differ.
/// No owner, token, session, device clock or confirmation is in the envelope.
final class ProgressCommand {
  ProgressCommand._(
    this.key,
    this.canonicalEnvelope,
    this.operation,
    this.expectedVersion,
    this.timezone,
    this.preferenceVersion,
    this.data,
  );

  factory ProgressCommand({
    required String key,
    required String operation,
    required int expectedVersion,
    required String? timezone,
    required int preferenceVersion,
    required Map<String, dynamic> data,
  }) {
    return ProgressCommand.restore(
      key,
      progressCanonicalJson({
        'contract': progressServerContract,
        'operation': operation,
        'expected_version': expectedVersion,
        'context': {
          'timezone': timezone,
          'preference_version': preferenceVersion,
        },
        'data': data,
      }),
    );
  }

  factory ProgressCommand.restore(String key, String envelope) {
    progressWireUuid(key);
    if (utf8.encode(envelope).length > 16384) progressWireInvalid();
    final j = progressWireMap(progressDecodeJson(envelope));
    // Reject duplicate keys, alternate formatting and noncanonical persisted
    // bytes instead of silently normalizing an already pending command.
    if (progressCanonicalJson(j) != envelope) progressWireInvalid();
    progressWireKeys(j, [
      'contract',
      'operation',
      'expected_version',
      'context',
      'data',
    ]);
    if (j['contract'] != progressServerContract) progressWireInvalid();
    final op = progressWireText(j['operation']);
    const ops = [
      'preference_set',
      'phase_create',
      'phase_patch',
      'phase_delete',
      'phase_restore',
      'metric_create',
      'metric_patch',
      'metric_delete',
      'metric_restore',
    ];
    if (!ops.contains(op)) progressWireInvalid();
    final version = progressWireVersion(j['expected_version'], zero: true);
    if (version == 2147483647 ||
        (op.endsWith('_create') && version != 0) ||
        (op != 'preference_set' && !op.endsWith('_create') && version == 0)) {
      progressWireInvalid();
    }
    final c = progressWireMap(j['context']);
    progressWireKeys(c, ['timezone', 'preference_version']);
    final pv = progressWireVersion(c['preference_version'], zero: true);
    final z = c['timezone'] == null ? null : progressWireText(c['timezone']);
    if ((pv == 0) != (z == null)) progressWireInvalid();
    if (z != null) progressTimezoneShape(z);
    if (op != 'preference_set' && z == null) progressWireInvalid();
    final d = progressWireMap(j['data']);
    if (op == 'preference_set') {
      progressWireKeys(d, ['timezone']);
      progressTimezoneShape(progressWireText(d['timezone']));
      if (version != pv) progressWireInvalid();
    } else {
      progressWireUuid(d['id']);
      if (op.startsWith('metric_')) {
        progressWireKeys(
          d,
          ['id', 'date'],
          op == 'metric_delete'
              ? ['id', 'date']
              : ['id', 'date', 'weight_kg', 'waist_cm'],
        );
        ProgressDate.parse(progressWireText(d['date']));
        for (final k in ['weight_kg', 'waist_cm']) {
          if (d.containsKey(k)) progressWireValue(d[k]);
        }
        if (op == 'metric_create' &&
            d['weight_kg'] == null &&
            d['waist_cm'] == null) {
          progressWireInvalid();
        }
      } else if (op == 'phase_delete') {
        progressWireKeys(d, ['id']);
      } else {
        progressWireKeys(d, [
          'id',
          'start_date',
          'end_date',
          'name',
          'objective',
          'note',
        ]);
        decodeProgressPhase({
          ...d,
          'owner_id': key,
          'version': 1,
          'deleted': false,
        }, key);
      }
    }
    return ProgressCommand._(
      key,
      envelope,
      op,
      version,
      z,
      pv,
      Map.unmodifiable(d),
    );
  }
  final String key, canonicalEnvelope, operation;
  final int expectedVersion, preferenceVersion;
  final String? timezone;
  final Map<String, dynamic> data;
}

ProgressGoalPhase decodeProgressPhase(Object? value, String owner) {
  final j = progressWireMap(value);
  progressWireKeys(j, [
    'id',
    'owner_id',
    'start_date',
    'end_date',
    'name',
    'objective',
    'note',
    'version',
    'deleted',
  ]);
  if (progressWireUuid(j['owner_id']) != owner) progressWireInvalid();
  return ProgressGoalPhase(
    id: progressWireUuid(j['id']),
    ownerId: owner,
    range: ProgressRange(
      ProgressDate.parse(progressWireText(j['start_date'])),
      ProgressDate.parse(progressWireText(j['end_date'])),
    ),
    name: progressWireText(j['name']),
    objective: progressWireText(j['objective']),
    note: progressWireText(j['note']),
    version: progressWireVersion(j['version']),
    deleted: progressWireBool(j['deleted']),
  );
}

ProgressDailyMetric decodeProgressMetric(Object? value, String owner) {
  final j = progressWireMap(value);
  progressWireKeys(j, [
    'id',
    'owner_id',
    'date',
    'timezone_snapshot',
    'version',
    'deleted',
    'weight_kg',
    'waist_cm',
  ]);
  if (progressWireUuid(j['owner_id']) != owner) progressWireInvalid();
  return ProgressDailyMetric(
    id: progressWireUuid(j['id']),
    ownerId: owner,
    date: ProgressDate.parse(progressWireText(j['date'])),
    timezoneSnapshot: progressWireText(j['timezone_snapshot']),
    version: progressWireVersion(j['version']),
    deleted: progressWireBool(j['deleted']),
    weight: progressWireValue(j['weight_kg']),
    waist: progressWireValue(j['waist_cm']),
  );
}

List<dynamic> progressWireList(Object? value, int limit) {
  if (value is! List || value.length > limit) progressWireInvalid();
  return value;
}

ProgressSnapshot decodeProgressSnapshot(
  Object? value,
  String owner,
  ProgressRange range,
) {
  final j = progressWireMap(value);
  progressWireKeys(j, [
    'from',
    'to',
    'revision',
    'phases',
    'metrics',
    'photos',
  ]);
  if (j['from'] != range.start.value ||
      j['to'] != range.end.value ||
      !RegExp(r'^[0-9a-f]{64}$').hasMatch(progressWireText(j['revision']))) {
    progressWireInvalid();
  }
  final phases = progressWireList(
    j['phases'],
    1000,
  ).map((v) => decodeProgressPhase(v, owner)).toList();
  final metrics = progressWireList(
    j['metrics'],
    5000,
  ).map((v) => decodeProgressMetric(v, owner)).toList();
  final photos = progressWireList(j['photos'], 5000).map((v) {
    final p = progressWireMap(v);
    progressWireKeys(p, ['id', 'owner_id', 'date', 'version', 'state']);
    if (progressWireUuid(p['owner_id']) != owner) progressWireInvalid();
    final state = progressWireText(p['state']);
    const states = {
      'reserved': ProgressPhotoState.reserved,
      'uploading': ProgressPhotoState.uploading,
      'processing': ProgressPhotoState.processing,
      'ready': ProgressPhotoState.ready,
      'failed': ProgressPhotoState.failed,
      'delete_pending': ProgressPhotoState.deletePending,
      'deleted': ProgressPhotoState.deleted,
    };
    if (!states.containsKey(state)) progressWireInvalid();
    return ProgressPhoto(
      id: progressWireUuid(p['id']),
      ownerId: owner,
      date: ProgressDate.parse(progressWireText(p['date'])),
      version: progressWireVersion(p['version']),
      state: states[state]!,
    );
  }).toList();
  void sorted(List<String> keys) {
    for (var i = 1; i < keys.length; i++) {
      if (keys[i - 1].compareTo(keys[i]) >= 0) progressWireInvalid();
    }
  }

  sorted(phases.map((p) => '${p.range.start.value}/${p.id}').toList());
  sorted(metrics.map((p) => '${p.date.value}/${p.id}').toList());
  sorted(photos.map((p) => '${p.date.value}/${p.id}').toList());
  return ProgressSnapshot(
    ownerId: owner,
    range: range,
    revision: j['revision'] as String,
    phases: phases,
    metrics: metrics,
    photos: photos,
  );
}

/// Decodes historical receipts too: binding is to original command, not today's
/// context or current row. Pending recovery additionally compares exact target.
Map<String, dynamic> decodeProgressTarget(
  Object? value,
  String owner,
  ProgressCommand command,
) {
  final j = progressWireMap(value), op = command.operation, d = command.data;
  if (progressWireVersion(j['version']) != command.expectedVersion + 1) {
    progressWireInvalid();
  }
  if (op == 'preference_set') {
    progressWireKeys(j, ['timezone', 'version']);
    if (j['timezone'] != d['timezone']) progressWireInvalid();
  } else {
    if (j['id'] != d['id']) progressWireInvalid();
    if (op.startsWith('metric_')) {
      final m = decodeProgressMetric(j, owner);
      if (m.date.value != d['date'] ||
          m.deleted != (op == 'metric_delete') ||
          (op == 'metric_create' && m.timezoneSnapshot != command.timezone)) {
        progressWireInvalid();
      }
      for (final k in ['weight_kg', 'waist_cm']) {
        if (d.containsKey(k) && j[k] != d[k]) progressWireInvalid();
      }
    } else {
      final p = decodeProgressPhase(j, owner);
      if (p.deleted != (op == 'phase_delete')) progressWireInvalid();
      for (final k in d.keys) {
        if (j[k] != d[k]) progressWireInvalid();
      }
    }
  }
  return Map.unmodifiable(j);
}

List<String> progressTargetWarnings(
  Map<String, dynamic> target,
  ProgressCommand command,
) {
  if (!command.operation.startsWith('metric_')) return const [];
  final w = progressWireValue(target['weight_kg']),
      s = progressWireValue(target['waist_cm']);
  return [
    if (w?.needsWarning(ProgressMetricKind.weight) ?? false) 'weight_check',
    if (s?.needsWarning(ProgressMetricKind.waist) ?? false) 'waist_check',
  ];
}

sealed class ProgressReply {}

final class ProgressServerPreview extends ProgressReply {
  ProgressServerPreview({
    required this.command,
    required this.ownerId,
    required Map<String, dynamic> target,
    required List<String> warnings,
    required String previewId,
    required String secret,
    required this.issuedAt,
    required this.expiresAt,
  }) : target = decodeProgressTarget(target, ownerId, command),
       warnings = List.unmodifiable(warnings),
       _previewId = progressWireUuid(previewId),
       _secret = progressWireUuid(secret) {
    if (progressCanonicalJson(warnings) !=
            progressCanonicalJson(
              progressTargetWarnings(this.target, command),
            ) ||
        !issuedAt.isUtc ||
        !expiresAt.isUtc ||
        !expiresAt.isAfter(issuedAt) ||
        expiresAt.difference(issuedAt) > const Duration(minutes: 5)) {
      progressWireInvalid();
    }
  }
  final ProgressCommand command;
  final String ownerId, _previewId, _secret;
  final Map<String, dynamic> target;
  final List<String> warnings;
  final DateTime issuedAt, expiresAt;
  Map<String, dynamic> confirmationForTransport() => {
    'preview_id': _previewId,
    'secret': _secret,
  };
  // Proof is deliberately absent from durable pending and diagnostic strings.
  @override
  String toString() => 'ProgressServerPreview(redacted)';
}

enum ProgressOutcome { applied, rejected, unknown, notFound }

final class ProgressMutationResult extends ProgressReply {
  ProgressMutationResult(
    this.outcome, {
    Map<String, dynamic>? saved,
    this.replayed = false,
    this.stale = false,
  }) : saved = saved == null ? null : Map.unmodifiable(saved);
  final ProgressOutcome outcome;
  final Map<String, dynamic>? saved;
  final bool replayed, stale;
  // Even rejected/known_not_applied describes only that dispatch, not older
  // outstanding requests. No outcome except verified applied retires pending.
}
