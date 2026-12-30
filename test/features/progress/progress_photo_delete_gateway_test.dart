import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/config/supabase_config.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_photo_deletion.dart';
import 'package:noura/features/progress/data/progress_photo_delete_gateway.dart';
import 'package:noura/features/progress/data/progress_photo_delete_http.dart';
import 'package:noura/features/progress/data/progress_media_transport.dart';
import 'progress_photo_journal_test.dart' show photoTestId, photoTestBackend;
import 'progress_photo_delete_journal_test.dart' show deleteIntent;
import 'progress_photo_upload_gateway_test.dart'
    show PhotoCredentials, PhotoHttp;

Map<String, Object> deleteEnvelope({String outcome = 'DELETED'}) => {
  'protocol': progressPhotoDeleteProtocol,
  'owner_id': photoTestId(1),
  'photo_id': photoTestId(3),
  'command_id': photoTestId(4),
  'expected_version': 3,
  'request_id': photoTestId(9),
  'outcome': outcome,
  'absence_verified': outcome == 'DELETED',
  if (outcome != 'UNRESOLVED') 'version': outcome == 'DELETED' ? 5 : 4,
};
ProgressMediaHttpResponse deleteResponse({
  Map<String, Object>? value,
  String? raw,
  int status = 200,
  Map<String, String>? headers,
  Stream<List<int>>? body,
}) => ProgressMediaHttpResponse(
  status: status,
  headers:
      headers ??
      {'content-type': 'application/json', 'cache-control': 'no-store'},
  body:
      body ??
      Stream.value(utf8.encode(raw ?? jsonEncode(value ?? deleteEnvelope()))),
);

void main() {
  late PhotoCredentials credentials;
  late PhotoHttp http;
  late HttpProgressPhotoDeleteGateway gateway;
  late ProgressSessionScope scope;
  setUp(() {
    credentials = PhotoCredentials();
    http = PhotoHttp();
    scope = ProgressSessionScope(
      ownerId: photoTestId(1),
      isCurrent: () => true,
    );
    gateway = HttpProgressPhotoDeleteGateway.forTesting(
      backend: photoTestBackend,
      credentials: credentials,
      bearerFor: (_) => 'e30.e30.c2ln',
      http: http,
      requestId: () => photoTestId(9),
    );
  });
  tearDown(() => gateway.dispose());
  test('production gate denies before capture or HTTP', () async {
    final closed = HttpProgressPhotoDeleteGateway(
      config: const SupabaseConfig(
        url: progressMediaOrigin,
        publishableKey: 'sb_publishable_SYNTHETIC',
      ),
      credentials: credentials,
      bearerFor: (_) => throw StateError('must not capture'),
      http: http,
    );
    try {
      await expectLater(
        closed.request(
          scope,
          ProgressPhotoDeleteIntent(
            backend: progressMediaOrigin,
            ownerId: scope.ownerId,
            photoId: photoTestId(3),
            expectedVersion: 3,
            commandId: photoTestId(4),
          ),
        ),
        throwsA(isA<ProgressPhotoDeleteFailure>()),
      );
      expect(credentials.captures, 0);
      expect(http.calls, 0);
    } finally {
      closed.dispose();
    }
  });
  test(
    'request/status carry stable command/version; empty body and fresh request nonce',
    () async {
      final paths = <String>[];
      http.callback = (u, h, b, c) async {
        paths.add(u.path);
        expect(b, isEmpty);
        expect(h['x-noura-command-id'], photoTestId(4));
        expect(h['x-noura-photo-version'], '3');
        expect(h['x-noura-user-confirmed'], 'true');
        expect(h.keys.any((k) => k.contains('owner')), isFalse);
        return deleteResponse();
      };
      expect(
        (await gateway.request(
          scope,
          deleteIntent(),
        )).completes(deleteIntent()),
        isTrue,
      );
      await gateway.lookup(scope, deleteIntent());
      expect(paths, [
        '/functions/v1/progress-media/delete',
        '/functions/v1/progress-media/delete-status',
      ]);
      expect(credentials.captures, 2);
    },
  );
  for (final outcome in ['UNRESOLVED', 'DELETE_PENDING']) {
    test('$outcome never proves absence', () async {
      http.callback = (u, h, b, c) async =>
          deleteResponse(value: deleteEnvelope(outcome: outcome));
      final r = await gateway.lookup(scope, deleteIntent());
      expect(r.absenceVerified, isFalse);
      expect(r.completes(deleteIntent()), isFalse);
    });
  }
  final changes = <String, void Function(Map<String, Object>)>{
    'owner': (v) => v['owner_id'] = photoTestId(2),
    'photo': (v) => v['photo_id'] = photoTestId(2),
    'command': (v) => v['command_id'] = photoTestId(2),
    'expected version': (v) => v['expected_version'] = 2,
    'nonce': (v) => v['request_id'] = photoTestId(2),
    'protocol': (v) => v['protocol'] = 'other',
    'tombstone version': (v) => v['version'] = 4,
    'false proof': (v) => v['absence_verified'] = false,
    'unknown outcome': (v) => v['outcome'] = 'APPLIED',
    'extra URL': (v) => v['url'] = 'https://private.invalid',
  };
  for (final entry in changes.entries) {
    test('${entry.key} mismatch cannot complete', () async {
      final v = deleteEnvelope();
      entry.value(v);
      http.callback = (u, h, b, c) async => deleteResponse(value: v);
      await expectLater(
        gateway.lookup(scope, deleteIntent()),
        throwsA(isA<ProgressPhotoDeleteFailure>()),
      );
    });
  }
  for (final raw in [
    '{"outcome":"DELETED","outcome":"DELETED"}',
    '{"version":5,}',
    '[]',
    '{"secret":{"raw":"body"}}',
    'x' * 4097,
  ]) {
    test('malformed body ${raw.length} denied', () async {
      http.callback = (u, h, b, c) async => deleteResponse(raw: raw);
      await expectLater(
        gateway.lookup(scope, deleteIntent()),
        throwsA(isA<ProgressPhotoDeleteFailure>()),
      );
    });
  }
  for (final header in [
    <String, String>{'location': 'https://elsewhere.invalid'},
    <String, String>{'set-cookie': 's=private'},
    <String, String>{'content-encoding': 'gzip'},
    <String, String>{'content-length': '4097'},
    <String, String>{'cache-control': 'public'},
    <String, String>{'content-length': '1'},
  ]) {
    test('unsafe response headers $header denied', () async {
      http.callback = (u, h, b, c) async => deleteResponse(
        headers: {
          'content-type': 'application/json',
          'cache-control': 'no-store',
          ...header,
        },
      );
      await expectLater(
        gateway.request(scope, deleteIntent()),
        throwsA(isA<ProgressPhotoDeleteFailure>()),
      );
    });
  }
  test(
    'HTTP400 semantic/body cannot bypass fixed successful envelope',
    () async {
      http.callback = (u, h, b, c) async => deleteResponse(status: 400);
      await expectLater(
        gateway.lookup(scope, deleteIntent()),
        throwsA(isA<ProgressPhotoDeleteFailure>()),
      );
    },
  );
  test(
    'scope/lease revocation before body completion drops positive reply',
    () async {
      final body = StreamController<List<int>>();
      final started = Completer<void>();
      http.callback = (u, h, b, c) async {
        started.complete();
        return deleteResponse(body: body.stream);
      };
      final reply = gateway.lookup(scope, deleteIntent());
      final rejected = expectLater(
        reply,
        throwsA(isA<ProgressPhotoDeleteFailure>()),
      );
      await started.future;
      credentials.active = false;
      body.add(utf8.encode(jsonEncode(deleteEnvelope())));
      await body.close();
      await rejected;
    },
  );
  test(
    'dispose cancels pending HTTP and consumes a late arriving body',
    () async {
      final pending = Completer<ProgressMediaHttpResponse>(),
          started = Completer<void>(),
          closed = Completer<void>();
      http.callback = (u, h, b, c) {
        started.complete();
        return pending.future;
      };
      final work = gateway.request(scope, deleteIntent());
      await started.future;
      gateway.dispose();
      await expectLater(work, throwsA(isA<ProgressPhotoDeleteFailure>()));
      final body = StreamController<List<int>>(
        onCancel: () => closed.complete(),
      );
      pending.complete(deleteResponse(body: body.stream));
      await closed.future;
      await body.close();
    },
  );
  test(
    'native port denies wrong endpoint/canceled requests before opening socket',
    () async {
      final port = createProgressPhotoDeleteHttpForLoopback(
        Uri.parse(photoTestBackend),
      );
      for (final path in [
        '/functions/v1/progress-media/upload',
        '/functions/v1/progress-media/erase-once',
      ]) {
        await expectLater(
          port.post(
            uri: Uri.parse('$photoTestBackend$path'),
            headers: {},
            body: Uint8List(0),
            cancellation: ProgressMediaCancellation(),
          ),
          throwsA(isA<ProgressPhotoDeleteFailure>()),
        );
      }
    },
  );
  test('test composition cannot target remote or URL credentials/path', () {
    for (final url in [
      progressMediaOrigin,
      'http://example.com',
      'http://u:p@127.0.0.1',
      'http://127.0.0.1/path',
      'http://127.0.0.1?x=1',
    ]) {
      expect(
        () => HttpProgressPhotoDeleteGateway.forTesting(
          backend: url,
          credentials: credentials,
          bearerFor: (_) => 'e30.e30.c2ln',
          http: http,
        ),
        throwsA(isA<ProgressPhotoDeleteFailure>()),
      );
    }
  });
}
