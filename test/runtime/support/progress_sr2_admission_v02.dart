import 'dart:io';

/// Local operator admission, never JWT/DB authorization. Only the prepared
/// entry's private Python pipe consumes real broker evidence. No start ships.
final class Sr2Admission {
  Sr2Admission.synthetic(this.endpoint)
    : synthetic = true,
      runId = 'synthetic',
      root = null,
      expires = null {
    _need(
      endpoint.scheme == 'http' &&
          {'127.0.0.1', '::1'}.contains(endpoint.host) &&
          endpoint.userInfo.isEmpty &&
          !endpoint.hasQuery &&
          !endpoint.hasFragment,
    );
  }

  Sr2Admission.fromBroker(Map<String, dynamic> value)
    : synthetic = false,
      endpoint = Uri.parse(value['endpoint'] as String),
      runId = value['run_id'] as String,
      root = Directory(value['root'] as String),
      expires = DateTime.parse(value['expires_at'] as String) {
    _need(
      value['kind'] == 'SR2V2_VALIDATED_BROKER_ADMISSION' &&
          value['m2_idle'] == true,
    );
    _need(endpoint.toString() == 'https://wuhxwgbhioooibquvbrt.supabase.co');
    _need(
      RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
      ).hasMatch(runId),
    );
    _need(
      RegExp(r'^[0-9a-f]{64}$').hasMatch(value['preflight_sha256'] as String),
    );
    final expected = Directory(
      '${Platform.environment['LOCALAPPDATA']}/NouraAI/validation/m3-sdk-sr2-v2/$runId',
    );
    _need(
      root!.resolveSymbolicLinksSync() == expected.resolveSymbolicLinksSync(),
    );
    _need(
      File('${root!.path}/started.json').existsSync() &&
          File('${root!.path}/credentials-consumed.json').existsSync(),
    );
    assertCurrent();
  }

  final bool synthetic;
  final Uri endpoint;
  final String runId;
  final Directory? root;
  final DateTime? expires;

  void assertCurrent() {
    if (!synthetic) {
      final now = DateTime.now().toUtc();
      _need(
        expires!.isUtc &&
            expires!.isAfter(now) &&
            expires!.difference(now) <= const Duration(minutes: 30),
      );
    }
  }

  bool allows(Uri uri) {
    assertCurrent();
    return uri.scheme == endpoint.scheme &&
        uri.host == endpoint.host &&
        uri.port == endpoint.port &&
        uri.userInfo.isEmpty &&
        !uri.hasQuery &&
        !uri.hasFragment &&
        (uri.path.isEmpty || uri.path == '/');
  }

  static void _need(bool ok) {
    if (!ok) {
      throw const FormatException('SR2 admission rejected; preserve evidence.');
    }
  }
}
