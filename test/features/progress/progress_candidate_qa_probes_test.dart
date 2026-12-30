import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noura/core/config/supabase_config.dart';
import 'package:noura/dev/progress_candidate_qa_probes.dart';
import 'package:noura/features/progress/application/progress_runtime_policy.dart';
import 'package:noura/features/progress/data/supabase_progress_gateway.dart';
import 'package:noura/features/progress/data/progress_direct_photo_gateway.dart'
    show progressClientJpegDescriptor;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'progress_native_photo_picker_test.dart' show entryTestJpeg;

void main() {
  const origin = 'http://127.0.0.1:19999';
  const owner = '00000000-0000-0000-0000-000000000001';
  const other = '00000000-0000-0000-0000-000000000002';
  const photo = '00000000-0000-0000-0000-000000000003';
  const dest = '00000000-0000-0000-0000-000000000004';
  const token = 'synthetic-user-bearer';

  test(
    'owner control checks actual JPEG SHA and uses same authenticated route as negative read',
    () async {
      final jpeg = entryTestJpeg();
      final probe = ProgressCandidateQaProbe.forSyntheticTests(
        origin: origin,
        token: token,
        actorId: owner,
        isCurrent: () => true,
        inner: MockClient((r) async {
          expect(r.url.path, '/functions/v1/noura-progress-photo-read');
          return http.Response.bytes(jpeg, 200);
        }),
      );
      addTearDown(probe.close);
      expect(
        await probe.run(
          probe: ProgressQaNegativeProbe.ownerRead,
          ownerId: owner,
          photoId: photo,
          expectedSha256:
              progressClientJpegDescriptor(jpeg)['p_sha256'] as String,
        ),
        ProgressQaProbeOutcome.verifiedOwnerRead,
      );
    },
  );

  test(
    'hosted masked not_found is distinct from explicit denial and generic failure',
    () async {
      for (final field in ['code', 'error']) {
        final probe = ProgressCandidateQaProbe.forSyntheticTests(
          origin: origin,
          token: token,
          actorId: other,
          isCurrent: () => true,
          inner: MockClient(
            (_) async => http.Response(
              jsonEncode({
                field: field == 'code' ? 'NoSuchKey' : 'not_found',
                'message': 'sensitive',
              }),
              400,
            ),
          ),
        );
        expect(
          await probe.run(
            probe: ProgressQaNegativeProbe.foreignRead,
            ownerId: owner,
            photoId: photo,
          ),
          ProgressQaProbeOutcome.maskedNotFound,
        );
        expect(probe.httpStatus, 400);
        probe.close();
      }
    },
  );

  test(
    'default QA flag rejects DEV before HTTP and does not enable Auth',
    () async {
      expect(progressCandidateQaProbesApproved, isFalse);
      final client = SupabaseClient(
        progressMediaOrigin,
        'sb_publishable_SYNTHETIC',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      final source = SupabaseProgressSessionSource(client);
      try {
        expect(
          () => ProgressCandidateQaProbe.fromCandidate(
            config: const SupabaseConfig(
              url: progressMediaOrigin,
              publishableKey: 'sb_publishable_SYNTHETIC',
            ),
            client: client,
            source: source,
            policy: const ProgressRuntimePolicy.closed(),
            anonymous: true,
          ),
          throwsStateError,
        );
        expect(client.auth.currentSession, isNull);
      } finally {
        source.dispose();
        await client.dispose();
      }
    },
  );

  for (final kind in ProgressQaNegativeProbe.values.where(
    (k) => k != ProgressQaNegativeProbe.ownerRead,
  )) {
    test(
      'SDK negative $kind dispatches exactly once, freezes actor and sanitizes denial',
      () async {
        var calls = 0;
        final anonymous = kind == ProgressQaNegativeProbe.anonymousRead;
        final actor = anonymous
            ? null
            : kind == ProgressQaNegativeProbe.foreignRead
            ? other
            : owner;
        final probe = ProgressCandidateQaProbe.forSyntheticTests(
          origin: origin,
          token: anonymous ? null : token,
          actorId: actor,
          isCurrent: () => true,
          inner: MockClient((request) async {
            calls++;
            expect(request.url.origin, origin);
            expect(
              request.url.path,
              anyOf(
                startsWith('/storage/v1/object/'),
                '/functions/v1/noura-progress-photo-read',
              ),
            );
            expect(request.url.path, isNot(contains('/auth/')));
            expect(
              request.headers['authorization'],
              'Bearer ${anonymous ? 'sb_publishable_SYNTHETIC' : token}',
            );
            expect(request.headers['cache-control'], 'no-store');
            expect(request.followRedirects, isFalse);
            if (kind == ProgressQaNegativeProbe.foreignRead || anonymous) {
              expect(request.method, 'POST');
              expect(jsonDecode(request.body), {
                'owner_id': owner,
                'photo_id': photo,
              });
            } else if (kind == ProgressQaNegativeProbe.canonicalRead) {
              expect(request.method, 'GET');
              expect(request.url.path, endsWith('/$owner/$photo.jpg'));
            } else if (kind == ProgressQaNegativeProbe.upsert) {
              expect(request.headers['x-upsert'], 'true');
            } else if (kind == ProgressQaNegativeProbe.sign) {
              expect(request.url.path, contains('/sign/'));
            } else if (kind == ProgressQaNegativeProbe.copy ||
                kind == ProgressQaNegativeProbe.move) {
              expect(
                jsonDecode(request.body)['sourceKey'],
                '$owner/$photo.jpg',
              );
              expect(
                jsonDecode(request.body)['destinationKey'],
                '$owner/$dest.jpg',
              );
            } else {
              expect(request.url.path, endsWith('/list/progress-private'));
            }
            return http.Response(
              jsonEncode({
                'statusCode': '403',
                'error': 'AccessDenied',
                'message': 'SENSITIVE_SYNTHETIC_BODY_MUST_NOT_ESCAPE',
              }),
              400,
            );
          }),
        );
        addTearDown(probe.close);
        expect(
          await probe.run(
            probe: kind,
            ownerId: owner,
            photoId: photo,
            destinationId: dest,
            jpeg: entryTestJpeg(),
          ),
          ProgressQaProbeOutcome.denied,
        );
        expect(calls, 1);
        expect(probe.httpStatus, 400);
        expect(probe.semanticCode, 'AccessDenied');
        await expectLater(
          probe.run(
            probe: kind,
            ownerId: owner,
            photoId: photo,
            destinationId: dest,
            jpeg: entryTestJpeg(),
          ),
          throwsStateError,
        );
        expect(calls, 1);
        expect(probe.toString(), 'ProgressCandidateQaProbe(redacted)');
      },
    );
  }

  test(
    'generic 400/404, auth 401, empty list and unexpected signed capability remain distinct',
    () async {
      for (final scenario in [
        '400',
        '404',
        '401',
        'emptyList',
        'nonemptyList',
        'signed',
      ]) {
        var calls = 0;
        final probe = ProgressCandidateQaProbe.forSyntheticTests(
          origin: origin,
          token: token,
          actorId: owner,
          isCurrent: () => true,
          inner: MockClient((_) async {
            calls++;
            return switch (scenario) {
              'emptyList' => http.Response('[]', 200),
              'nonemptyList' => http.Response(
                '[{"name":"synthetic.jpg"}]',
                200,
              ),
              'signed' => http.Response(
                '{"signedURL":"/object/sign/SYNTHETIC_DO_NOT_USE"}',
                200,
              ),
              _ => http.Response(
                jsonEncode({'message': 'synthetic'}),
                int.parse(scenario),
              ),
            };
          }),
        );
        final result = await probe.run(
          probe: scenario.endsWith('List')
              ? ProgressQaNegativeProbe.list
              : ProgressQaNegativeProbe.sign,
          ownerId: owner,
          photoId: photo,
        );
        expect(
          result,
          scenario == '401'
              ? ProgressQaProbeOutcome.authenticationRejected
              : {'signed', 'nonemptyList'}.contains(scenario)
              ? ProgressQaProbeOutcome.unexpectedAllowed
              : ProgressQaProbeOutcome.unresolved,
        );
        expect(calls, 1);
        probe.close();
      }
    },
  );

  test(
    'stale actor before/after request and redirects cannot yield denial PASS',
    () async {
      for (final mode in ['before', 'after', 'redirect']) {
        var current = mode != 'before', calls = 0;
        final probe = ProgressCandidateQaProbe.forSyntheticTests(
          origin: origin,
          token: token,
          actorId: other,
          isCurrent: () => current,
          inner: MockClient((_) async {
            calls++;
            if (mode == 'after') current = false;
            return mode == 'redirect'
                ? http.Response(
                    '',
                    302,
                    headers: {'location': 'https://synthetic.invalid'},
                  )
                : http.Response(
                    '{"statusCode":"403","error":"AccessDenied"}',
                    403,
                  );
          }),
        );
        final result = probe.run(
          probe: ProgressQaNegativeProbe.foreignRead,
          ownerId: owner,
          photoId: photo,
        );
        if (mode == 'before') {
          await expectLater(result, throwsStateError);
          expect(calls, 0);
        } else {
          expect(await result, ProgressQaProbeOutcome.unresolved);
          expect(calls, 1);
        }
        probe.close();
      }
    },
  );

  test(
    'late SDK response after close is unresolved; no second request',
    () async {
      final started = Completer<void>(), release = Completer<void>();
      var calls = 0;
      final probe = ProgressCandidateQaProbe.forSyntheticTests(
        origin: origin,
        token: token,
        actorId: other,
        isCurrent: () => true,
        inner: MockClient((_) async {
          calls++;
          started.complete();
          await release.future;
          return http.Response.bytes(entryTestJpeg(), 200);
        }),
      );
      final pending = probe.run(
        probe: ProgressQaNegativeProbe.foreignRead,
        ownerId: owner,
        photoId: photo,
      );
      await started.future;
      probe.close();
      release.complete();
      expect(await pending, ProgressQaProbeOutcome.unresolved);
      expect(calls, 1);
    },
  );
}
