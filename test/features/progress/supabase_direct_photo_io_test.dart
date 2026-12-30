import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:noura/features/progress/application/progress_photo_submission.dart';
import 'package:noura/features/progress/data/progress_media_transport.dart';
import 'package:noura/features/progress/data/supabase_direct_photo_io.dart';

void main() {
  const token = 'synthetic-not-a-real-jwt';
  const key = 'synthetic-publishable-not-a-real-key';
  const path =
      '00000000-0000-0000-0000-000000000001/00000000-0000-0000-0000-000000000002.jpg';
  final jpeg = Uint8List.fromList([255, 216, 255, 217]);

  test(
    'M6 strips server cookies without dropping successful RPC responses',
    () async {
      var calls = 0;
      final client = createProgressPhotoSdkTransportForTesting(
        token: token,
        key: key,
        check: () {},
        inner: MockClient((request) async {
          calls++;
          expect(request.headers.containsKey('cookie'), isFalse);
          return http.Response(
            '{"state":"reserved"}',
            200,
            headers: {
              'Set-Cookie': 'synthetic=discard',
              'content-type': 'application/json',
            },
          );
        }),
      );
      addTearDown(client.close);
      for (final name in ['sdk_photo_reserve', 'sdk_photo_inspect']) {
        final reply = await client.post(
          Uri.parse('$progressMediaOrigin/rest/v1/rpc/$name'),
          headers: {
            'Authorization': 'Bearer $token',
            'apikey': key,
            'Cookie': 'synthetic=discard',
          },
        );
        expect(reply.statusCode, 200);
        expect(reply.headers.containsKey('set-cookie'), isFalse);
        expect(reply.headers['content-type'], 'application/json');
        expect(jsonDecode(reply.body)['state'], 'reserved');
      }
      expect(calls, 2);
    },
  );

  test(
    'real SDK serialization uses four allowed routes and frozen headers',
    () async {
      final requests = <http.Request>[];
      final transport = createProgressPhotoSdkTransportForTesting(
        token: token,
        key: key,
        check: () {},
        inner: MockClient((request) async {
          requests.add(request);
          expect(request.url.origin, progressMediaOrigin);
          expect(request.headers['authorization'], 'Bearer $token');
          expect(request.headers['apikey'], key);
          expect(request.headers['cache-control'], 'no-store');
          expect(request.headers['accept-encoding'], 'identity');
          expect(request.followRedirects, isFalse);
          expect(request.headers.containsKey('cookie'), isFalse);
          if (request.url.path.startsWith('/rest/')) {
            expect(request.headers['content-profile'], 'noura_progress_api');
            return http.Response('{"photo_id":"synthetic"}', 200);
          }
          if (request.url.path == '/functions/v1/noura-progress-photo-read') {
            expect(request.method, 'POST');
            expect(jsonDecode(request.body), {
              'owner_id': path.split('/').first,
              'photo_id': path.split('/').last.replaceAll('.jpg', ''),
            });
            expect(request.url.path, '/functions/v1/noura-progress-photo-read');
            return http.Response.bytes(
              jpeg,
              200,
              headers: {
                'content-type': 'image/jpeg',
                'cache-control': 'private, no-store',
                'x-noura-photo-version': '3',
              },
            );
          }
          if (request.method == 'DELETE') {
            expect(jsonDecode(request.body), {
              'prefixes': [path],
            });
            return http.Response('[]', 200);
          }
          expect(request.headers['x-upsert'], 'false');
          expect(
            request.headers['content-type'],
            startsWith('multipart/form-data;'),
          );
          final multipart = latin1.decode(request.bodyBytes);
          expect(multipart, contains('content-type: image/jpeg'));
          expect(multipart, contains(latin1.decode(jpeg)));
          return http.Response(
            jsonEncode({'Key': 'progress-private/$path'}),
            200,
          );
        }),
      );
      final sdk = SupabaseClient(
        progressMediaOrigin,
        key,
        httpClient: transport,
        accessToken: () async => token,
      );
      try {
        for (final name in ['reserve', 'begin', 'inspect', 'delete']) {
          await sdk
              .schema('noura_progress_api')
              .rpc('sdk_photo_$name', params: {'p_photo': 'synthetic'});
        }
        await sdk.storage
            .from('progress-private')
            .uploadBinary(
              path,
              jpeg,
              fileOptions: const FileOptions(
                contentType: 'image/jpeg',
                upsert: false,
                cacheControl: '0',
              ),
              retryAttempts: 0,
            );
        expect(await sdk.storage.from('progress-private').download(path), jpeg);
        await sdk.storage.from('progress-private').remove([path]);
        expect(requests.length, 7);
        expect(requests.where((r) => r.url.path.contains('/auth/')), isEmpty);
        await expectLater(
          sdk.storage
              .from('progress-private')
              .uploadBinary(
                path,
                jpeg,
                fileOptions: const FileOptions(
                  contentType: 'image/jpeg',
                  upsert: true,
                ),
                retryAttempts: 0,
              ),
          throwsA(isA<ProgressPhotoSubmissionFailure>()),
        );
        expect(requests.length, 7);
      } finally {
        await sdk.dispose();
        transport.close();
      }
    },
  );

  test(
    'guard rejects sign/list/copy/upsert method/other origin before HTTP',
    () async {
      var dispatched = 0;
      final client = createProgressPhotoSdkTransportForTesting(
        token: token,
        key: key,
        check: () {},
        inner: MockClient((_) async {
          dispatched++;
          return http.Response('{}', 200);
        }),
      );
      try {
        for (final suffix in [
          'sign/progress-private/$path',
          'list/progress-private',
          'copy',
          'move',
        ]) {
          await expectLater(
            client.post(
              Uri.parse('$progressMediaOrigin/storage/v1/object/$suffix'),
              headers: {'Authorization': 'Bearer $token', 'apikey': key},
            ),
            throwsA(isA<ProgressPhotoSubmissionFailure>()),
          );
        }
        await expectLater(
          client.put(
            Uri.parse(
              '$progressMediaOrigin/storage/v1/object/progress-private/$path',
            ),
            headers: {'Authorization': 'Bearer $token', 'apikey': key},
          ),
          throwsA(isA<ProgressPhotoSubmissionFailure>()),
        );
        await expectLater(
          client.get(
            Uri.parse(
              'https://example.invalid/storage/v1/object/authenticated/progress-private/$path',
            ),
            headers: {'Authorization': 'Bearer $token', 'apikey': key},
          ),
          throwsA(isA<ProgressPhotoSubmissionFailure>()),
        );
        expect(dispatched, 0);
      } finally {
        client.close();
      }
    },
  );

  test(
    'HTTP boundary denies stale session and redirects without following',
    () async {
      var current = false;
      var dispatched = 0;
      final client = createProgressPhotoSdkTransportForTesting(
        token: token,
        key: key,
        check: () {
          if (!current) throw const ProgressPhotoSubmissionFailure();
        },
        inner: MockClient((_) async {
          dispatched++;
          return http.Response(
            '',
            302,
            headers: {'location': 'https://example.invalid/'},
          );
        }),
      );
      try {
        Future<http.Response> get() => client.get(
          Uri.parse(
            '$progressMediaOrigin/storage/v1/object/progress-private/$path',
          ),
          headers: {'Authorization': 'Bearer $token', 'apikey': key},
        );
        await expectLater(
          get(),
          throwsA(isA<ProgressPhotoSubmissionFailure>()),
        );
        expect(dispatched, 0);
        current = true;
        await expectLater(
          get(),
          throwsA(isA<ProgressPhotoSubmissionFailure>()),
        );
        expect(dispatched, 1);
      } finally {
        client.close();
      }
    },
  );
  test(
    'Edge bytes must be private no-store and version3; no body exposed otherwise',
    () async {
      for (final headers in <Map<String, String>>[
        {},
        {'content-type': 'image/jpeg', 'x-noura-photo-version': '3'},
        {
          'content-type': 'image/jpeg',
          'cache-control': 'no-store',
          'x-noura-photo-version': '4',
        },
      ]) {
        var calls = 0;
        final client = createProgressPhotoSdkTransportForTesting(
          token: token,
          key: key,
          check: () {},
          inner: MockClient((r) async {
            calls++;
            expect(r.method, 'POST');
            expect(r.url.path, '/functions/v1/noura-progress-photo-read');
            return http.Response.bytes(jpeg, 200, headers: headers);
          }),
        );
        await expectLater(
          client.get(
            Uri.parse(
              '$progressMediaOrigin/storage/v1/object/progress-private/$path',
            ),
            headers: {'Authorization': 'Bearer $token', 'apikey': key},
          ),
          throwsA(isA<ProgressPhotoSubmissionFailure>()),
        );
        expect(calls, 1);
        client.close();
      }
    },
  );
}
