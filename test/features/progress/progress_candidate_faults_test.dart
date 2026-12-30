import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noura/features/progress/data/progress_candidate_faults.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  const origin = 'http://127.0.0.1:19999';
  const a = '00000000-0000-0000-0000-000000000001';
  const b = '00000000-0000-0000-0000-000000000002';
  const photo = '00000000-0000-0000-0000-000000000003';
  const retained = '00000000-0000-0000-0000-000000000004';
  ProgressCandidateFaults faults() => ProgressCandidateFaults.forSyntheticTests(
    origin: origin,
    owner: a,
    retainedPhoto: retained,
  );
  Uri object(String id) =>
      Uri.parse('$origin/storage/v1/object/progress-private/$a/$id.jpg');

  test(
    'default launcher and live fault factory are closed; synthetic cannot target DEV',
    () {
      expect(progressCandidateQaLauncherEnabled, isFalse);
      expect(ProgressCandidateFaults.forCandidate, throwsStateError);
      expect(
        () => ProgressCandidateFaults.forSyntheticTests(
          origin: 'https://example.com',
          owner: a,
          retainedPhoto: retained,
        ),
        throwsStateError,
      );
    },
  );

  test(
    'offline read blocks before HTTP, preserves Auth and other owner, disarm restores reads',
    () async {
      final f = faults();
      var calls = 0;
      final c = f.wrap(
        MockClient((_) async {
          calls++;
          return http.Response('actual', 200);
        }),
      );
      addTearDown(c.close);
      expect(
        () => f.arm(
          ProgressQaFault.offlineReads,
          actor: b,
          isCurrent: () => true,
        ),
        throwsStateError,
      );
      f.arm(ProgressQaFault.offlineReads, actor: a, isCurrent: () => true);
      await expectLater(
        c.get(object(photo)),
        throwsA(isA<http.ClientException>()),
      );
      expect(calls, 0);
      await c.post(Uri.parse('$origin/auth/v1/logout?scope=local'));
      await c.get(
        Uri.parse('$origin/storage/v1/object/progress-private/$b/$photo.jpg'),
      );
      expect(calls, 2);
      f.disarm();
      expect((await c.get(object(photo))).body, 'actual');
      expect(calls, 3);
    },
  );

  test(
    'Edge POST offline read stops before send and preserves other actor',
    () async {
      final f = faults();
      var calls = 0;
      final c = f.wrap(
        MockClient((_) async {
          calls++;
          return http.Response('actual', 200);
        }),
      );
      addTearDown(c.close);
      addTearDown(f.dispose);
      final url = Uri.parse('$origin/functions/v1/noura-progress-photo-read');
      f.arm(ProgressQaFault.offlineReads, actor: a, isCurrent: () => true);
      await expectLater(
        c.post(url, body: jsonEncode({'owner_id': a, 'photo_id': photo})),
        throwsA(isA<http.ClientException>()),
      );
      expect(calls, 0);
      expect(
        (await c.post(
          url,
          body: jsonEncode({'owner_id': b, 'photo_id': photo}),
        )).body,
        'actual',
      );
      expect(calls, 1);
      f.disarm();
      expect(
        (await c.post(
          url,
          body: jsonEncode({'owner_id': a, 'photo_id': photo}),
        )).body,
        'actual',
      );
      expect(calls, 2);
    },
  );

  for (final mode in [ProgressQaFault.uploadAck, ProgressQaFault.removeAck]) {
    test(
      '$mode discards only a real ACK, blocks exactly one matching SDK inspect and never resends',
      () async {
        final f = faults();
        final seen = <String>[];
        final c = f.wrap(
          MockClient((r) async {
            seen.add('${r.method}:${r.url.path}');
            return http.Response(
              '{}',
              200,
              headers: {'content-type': 'application/json'},
              request: r,
            );
          }),
        );
        final sdk = SupabaseClient(
          origin,
          'sb_publishable_SYNTHETIC',
          httpClient: c,
          postgrestOptions: const PostgrestClientOptions(retryEnabled: false),
        );
        addTearDown(sdk.dispose);
        f.arm(mode, actor: a, isCurrent: () => true);
        Future<void> write() async {
          if (mode == ProgressQaFault.uploadAck) {
            await c.post(
              object(photo),
              headers: {'x-upsert': 'false'},
              body: 'synthetic-jpeg',
            );
          } else {
            await c.delete(
              Uri.parse('$origin/storage/v1/object/progress-private'),
              body: jsonEncode({
                'prefixes': ['$a/$photo.jpg'],
              }),
            );
          }
        }

        await expectLater(write(), throwsA(isA<http.ClientException>()));
        expect(seen.length, 1);
        expect(f.waitingToBlockInspect, isTrue);
        await expectLater(
          sdk
              .schema('noura_progress_api')
              .rpc('sdk_photo_inspect', params: {'p_photo': photo}),
          throwsA(isA<http.ClientException>()),
        );
        expect(seen.length, 1);
        expect(f.waitingToBlockInspect, isFalse);
        await sdk
            .schema('noura_progress_api')
            .rpc('sdk_photo_inspect', params: {'p_photo': photo});
        expect(seen.length, 2);
        expect(f.events.where((s) => s.contains('ack_dropped')).length, 1);
        expect(
          f.events
              .where((s) => s.contains('inspect_blocked_before_send'))
              .length,
          1,
        );
      },
    );
  }

  test(
    'non-2xx response is returned truthfully and does not create an inspect fault',
    () async {
      final f = faults();
      final c = f.wrap(MockClient((_) async => http.Response('denied', 403)));
      addTearDown(c.close);
      f.arm(ProgressQaFault.uploadAck, actor: a, isCurrent: () => true);
      final response = await c.post(
        object(photo),
        headers: {'x-upsert': 'false'},
      );
      expect(response.statusCode, 403);
      expect(response.body, 'denied');
      expect(f.waitingToBlockInspect, isFalse);
      expect(f.events.any((s) => s.contains('ack_dropped')), isFalse);
    },
  );

  test(
    'retained fixture protected; scope invalidation blocks writes; logout still works',
    () async {
      final f = faults();
      var calls = 0, current = true;
      final c = f.wrap(
        MockClient((_) async {
          calls++;
          return http.Response(
            '{}',
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(c.close);
      f.arm(ProgressQaFault.uploadAck, actor: a, isCurrent: () => current);
      await expectLater(
        c.post(object(retained), headers: {'x-upsert': 'false'}),
        throwsA(isA<http.ClientException>()),
      );
      expect(calls, 0);
      current = false;
      await expectLater(
        c.post(object(photo), headers: {'x-upsert': 'false'}),
        throwsA(isA<http.ClientException>()),
      );
      expect(calls, 0);
      await c.post(Uri.parse('$origin/auth/v1/logout?scope=local'));
      expect(calls, 1);
    },
  );

  test(
    'cannot rearm in flight; explicit disarm prevents stale ACK from arming another fault',
    () async {
      final entered = Completer<void>(), release = Completer<void>();
      final f = faults();
      final c = f.wrap(
        MockClient((_) async {
          entered.complete();
          await release.future;
          return http.Response(
            '{}',
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(c.close);
      f.arm(ProgressQaFault.uploadAck, actor: a, isCurrent: () => true);
      final result = c.post(object(photo), headers: {'x-upsert': 'false'});
      await entered.future;
      expect(f.ackInFlight, isTrue);
      expect(
        () => f.arm(ProgressQaFault.removeAck, actor: a, isCurrent: () => true),
        throwsStateError,
      );
      f.disarm();
      release.complete();
      await expectLater(result, throwsA(isA<http.ClientException>()));
      expect(f.waitingToBlockInspect, isFalse);
      expect(f.ackInFlight, isFalse);
    },
  );
}
