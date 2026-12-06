import 'dart:convert';

import '../domain/workout.dart';

const workoutServerContractVersion = 'noura-workout-v2';

/// Stable warning identifiers, not localized prose. Server must bind the same
/// warning set and whole command in its own protected confirmation mechanism.
String workoutWarningSignature(Iterable<WorkoutIssue> warnings) {
  final keys =
      warnings
          .map((w) => jsonEncode([w.scope.name, w.resourceId, w.code]))
          .toList()
        ..sort();
  return jsonEncode(keys);
}

/// Opaque server response metadata, never client authorization proof. Only the
/// real server can verify the token/signature when executing a mutation.
final class WorkoutServerConfirmation {
  const WorkoutServerConfirmation({
    required this.token,
    required this.ownerId,
    required this.commandKey,
    required this.canonicalEnvelope,
    required this.warningSignature,
    required this.issuedAt,
    required this.expiresAt,
  });

  final String token;
  final String ownerId;
  final String commandKey;
  final String canonicalEnvelope;
  final String warningSignature;
  final DateTime issuedAt;
  final DateTime expiresAt;

  bool isBound({
    required String owner,
    required String key,
    required String envelope,
    required String warnings,
  }) =>
      token.isNotEmpty &&
      token == token.trim() &&
      token.length <= 4096 &&
      ownerId == owner &&
      commandKey == key &&
      canonicalEnvelope == envelope &&
      warningSignature == warnings &&
      issuedAt.isUtc &&
      expiresAt.isUtc &&
      expiresAt.isAfter(issuedAt) &&
      expiresAt.difference(issuedAt) <= const Duration(minutes: 5);

  bool isFresh(DateTime now) =>
      now.isUtc &&
      expiresAt.isAfter(now) &&
      !issuedAt.isAfter(now.add(const Duration(seconds: 30)));

  Map<String, Object?> toJson() => {
    'token': token,
    'owner_id': ownerId,
    'command_key': commandKey,
    'canonical_envelope': canonicalEnvelope,
    'warning_signature': warningSignature,
    'issued_at': issuedAt.toIso8601String(),
    'expires_at': expiresAt.toIso8601String(),
  };

  factory WorkoutServerConfirmation.fromJson(Object? value) {
    const keys = {
      'token',
      'owner_id',
      'command_key',
      'canonical_envelope',
      'warning_signature',
      'issued_at',
      'expires_at',
    };
    if (value is! Map<String, dynamic> ||
        value.length != keys.length ||
        !keys.every(value.containsKey) ||
        value.values.any((v) => v is! String)) {
      throw const FormatException('Invalid workout server confirmation.');
    }
    final result = WorkoutServerConfirmation(
      token: value['token'] as String,
      ownerId: value['owner_id'] as String,
      commandKey: value['command_key'] as String,
      canonicalEnvelope: value['canonical_envelope'] as String,
      warningSignature: value['warning_signature'] as String,
      issuedAt: DateTime.parse(value['issued_at'] as String),
      expiresAt: DateTime.parse(value['expires_at'] as String),
    );
    if (result.issuedAt.toIso8601String() != value['issued_at'] ||
        result.expiresAt.toIso8601String() != value['expires_at']) {
      throw const FormatException('Invalid workout confirmation timestamps.');
    }
    return result;
  }
}

final class WorkoutRemotePreview {
  WorkoutRemotePreview({
    required this.confirmation,
    required List<WorkoutIssue> warnings,
  }) : warnings = List.unmodifiable(warnings);
  final WorkoutServerConfirmation confirmation;
  final List<WorkoutIssue> warnings;
}
