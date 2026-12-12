import 'package:noura/features/progress/application/progress_protocol.dart';

const sdkOwner = '00000000-0000-0000-0000-000000000001';
const sdkOther = '00000000-0000-0000-0000-000000000002';
const sdkKey = '20000000-0000-0000-0000-000000000001';
const sdkRow = '30000000-0000-0000-0000-000000000001';
const sdkPreviewId = '40000000-0000-0000-0000-000000000001';
const sdkSecret = '50000000-0000-0000-0000-000000000001';

ProgressCommand sdkCommand({
  String key = sdkKey,
  String operation = 'metric_create',
  int version = 0,
  Map<String, dynamic>? data,
}) => ProgressCommand(
  key: key,
  operation: operation,
  expectedVersion: version,
  timezone: 'UTC',
  preferenceVersion: 1,
  data: data ?? {'id': sdkRow, 'date': '2026-12-06', 'weight_kg': '70.00'},
);

Map<String, dynamic> sdkTarget({
  String owner = sdkOwner,
  String weight = '70.00',
  int version = 1,
}) => {
  'id': sdkRow,
  'owner_id': owner,
  'date': '2026-12-06',
  'timezone_snapshot': 'UTC',
  'version': version,
  'deleted': false,
  'weight_kg': weight,
  'waist_cm': null,
};

ProgressServerPreview sdkPreview({
  ProgressCommand? command,
  Map<String, dynamic>? target,
  List<String> warnings = const [],
}) => ProgressServerPreview(
  command: command ?? sdkCommand(),
  ownerId: sdkOwner,
  target: target ?? sdkTarget(),
  warnings: warnings,
  previewId: sdkPreviewId,
  secret: sdkSecret,
  issuedAt: DateTime.utc(2026, 12, 6),
  expiresAt: DateTime.utc(2026, 12, 6, 0, 5),
);
