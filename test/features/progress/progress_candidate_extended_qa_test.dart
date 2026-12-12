import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noura/core/config/progress_candidate_qa_targets.dart';
import 'package:noura/dev/progress_candidate_qa_fixture.dart';
import 'package:noura/dev/progress_candidate_qa_probes.dart';
import 'package:noura/dev/progress_candidate_extended_qa_panel.dart';
import 'package:noura/dev/progress_candidate_qa_scenarios.dart';
import 'package:noura/features/progress/data/progress_candidate_faults.dart';
import 'package:noura/features/progress/data/progress_direct_photo_gateway.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_photo_submission.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const origin = 'http://127.0.0.1:19999';
const a = '00000000-0000-0000-0000-000000000001';
const b = '00000000-0000-0000-0000-000000000002';
ProgressCandidateFaults faults({bool extended = true}) =>
    ProgressCandidateFaults.forSyntheticTests(
      origin: origin,
      owner: a,
      retainedPhoto: progressQaProtectedPhoto,
      extended: extended,
    );
Uri object(String id) =>
    Uri.parse('$origin/storage/v1/object/progress-private/$a/$id.jpg');
void main() {
  test(
    'packaged synthetic JPEG has pinned descriptor; ordinary extended flag defaults closed',
    () {
      final d = progressClientJpegDescriptor(progressQaFixtureJpeg());
      expect(d['p_sha256'], progressQaFixtureSha256);
      expect(d['p_bytes'], 633);
      expect(d['p_width'], 8);
      expect(d['p_height'], 8);
      expect(progressCandidateExtendedQaEnabled, isFalse);
    },
  );
  for (final binding in ProgressQaActorBinding.values) {
    for (final kind in [
      ProgressQaNegativeProbe.sign,
      ProgressQaNegativeProbe.upsert,
      ProgressQaNegativeProbe.copy,
      ProgressQaNegativeProbe.move,
      ProgressQaNegativeProbe.list,
    ]) {
      test(
        'real SDK $binding $kind reaches one denial with frozen actor, never auth',
        () async {
          var calls = 0;
          final p = ProgressCandidateQaProbe.forSyntheticTests(
            origin: origin,
            token: binding == ProgressQaActorBinding.anonymous
                ? null
                : 'synthetic-bearer',
            actorId: switch (binding) {
              ProgressQaActorBinding.owner => a,
              ProgressQaActorBinding.foreign => b,
              _ => null,
            },
            isCurrent: () => true,
            inner: MockClient((r) async {
              calls++;
              expect(r.url.path, startsWith('/storage/v1/'));
              expect(r.url.path, isNot(contains('/auth/')));
              final auth = r.headers['authorization'];
              if (binding == ProgressQaActorBinding.anonymous) {
                expect(auth, isNot(contains('synthetic-bearer')));
              } else {
                expect(auth, 'Bearer synthetic-bearer');
              }
              return http.Response(
                '{"code":"AccessDenied","message":"private-body"}',
                403,
              );
            }),
          );
          final outcome = await p.run(
            probe: kind,
            ownerId: a,
            photoId: progressQaNegativePhoto,
            actorBinding: binding,
            destinationId: progressQaCopyDestination,
            jpeg: progressQaFixtureJpeg(),
          );
          expect(outcome, ProgressQaProbeOutcome.denied);
          expect(calls, 1);
          await expectLater(
            p.run(
              probe: kind,
              ownerId: a,
              photoId: progressQaNegativePhoto,
              actorBinding: binding,
              destinationId: progressQaCopyDestination,
              jpeg: progressQaFixtureJpeg(),
            ),
            throwsStateError,
          );
          expect(calls, 1);
          p.close();
        },
      );
    }
  }
  test(
    'sign success is drained and treated as unexpected allow without following capability',
    () async {
      var calls = 0;
      final p = ProgressCandidateQaProbe.forSyntheticTests(
        origin: origin,
        token: 'synthetic',
        actorId: a,
        isCurrent: () => true,
        inner: MockClient((_) async {
          calls++;
          return http.Response(
            '{"signedURL":"/object/sign/private-capability"}',
            200,
          );
        }),
      );
      expect(
        await p.run(
          probe: ProgressQaNegativeProbe.sign,
          ownerId: a,
          photoId: progressQaNegativePhoto,
        ),
        ProgressQaProbeOutcome.unexpectedAllowed,
      );
      expect(calls, 1);
      expect(p.semanticCode, isNull);
      p.close();
    },
  );
  test(
    'retained source and destination rejected before transport for mutating probes',
    () async {
      var calls = 0;
      for (final retainedSource in [true, false]) {
        final p = ProgressCandidateQaProbe.forSyntheticTests(
          origin: origin,
          token: 'synthetic',
          actorId: a,
          isCurrent: () => true,
          inner: MockClient((_) async {
            calls++;
            return http.Response('{}', 200);
          }),
        );
        await expectLater(
          p.run(
            probe: ProgressQaNegativeProbe.move,
            ownerId: a,
            photoId: retainedSource
                ? progressQaProtectedPhoto
                : progressQaNegativePhoto,
            destinationId: retainedSource
                ? progressQaMoveDestination
                : progressQaProtectedPhoto,
          ),
          throwsStateError,
        );
        p.close();
      }
      expect(calls, 0);
    },
  );
  for (final expire in [false, true]) {
    test(
      'stale-session capture no HTTP; requires signedout and unexpired; one old GET expire=$expire',
      () async {
        var calls = 0, current = true, signedOut = false;
        var elapsed = Duration.zero;
        final now = DateTime.now().toUtc();
        final p = ProgressCandidateStaleSessionProbe.forSyntheticTests(
          origin: origin,
          ownerId: a,
          token: 'synthetic-old',
          capturedCurrent: () => current,
          signedOut: () => signedOut,
          clock: () => now,
          elapsed: () => elapsed,
          expires: now.add(const Duration(minutes: 5)),
          inner: MockClient((r) async {
            calls++;
            expect(r.headers['authorization'], 'Bearer synthetic-old');
            return http.Response('{"code":"AccessDenied"}', 403);
          }),
        );
        addTearDown(p.close);
        expect(calls, 0);
        Future<ProgressQaProbeOutcome> send(bool confirmed) =>
            p.sendAfterSignOut(
              userConfirmed: confirmed,
              ownerId: a,
              photoId: progressQaNegativePhoto,
              expectedSha256: progressQaFixtureSha256,
            );
        await expectLater(send(true), throwsStateError);
        current = false;
        signedOut = true;
        await expectLater(send(false), throwsStateError);
        expect(calls, 0);
        if (expire) {
          elapsed = const Duration(minutes: 2);
          await expectLater(send(true), throwsStateError);
          expect(calls, 0);
        } else {
          expect(await send(true), ProgressQaProbeOutcome.denied);
          expect(calls, 1);
          await expectLater(send(true), throwsStateError);
          expect(calls, 1);
        }
      },
    );
  }
  test('extended faults default closed and retained target cannot arm', () {
    for (final mode in [
      ProgressQaFault.finalizeAck,
      ProgressQaFault.readAckHold,
      ProgressQaFault.uploadBodyHold,
    ]) {
      final f = faults(extended: false);
      expect(
        () => f.arm(
          mode,
          actor: a,
          isCurrent: () => true,
          targetPhoto: progressQaNegativePhoto,
        ),
        throwsStateError,
      );
      f.dispose();
      final g = faults();
      expect(
        () => g.arm(
          mode,
          actor: a,
          isCurrent: () => true,
          targetPhoto: progressQaProtectedPhoto,
        ),
        throwsStateError,
      );
      g.dispose();
    }
  });
  for (final edge in [false, true]) {
    test(
      'held actual read (Edge=$edge) drains body; old failure releases after session change; B traffic unaffected',
      () async {
        final f = faults();
        var current = true, calls = 0;
        final c = f.wrap(
          MockClient((_) async {
            calls++;
            return http.Response.bytes(progressQaFixtureJpeg(), 200);
          }),
        );
        f.arm(
          ProgressQaFault.readAckHold,
          actor: a,
          isCurrent: () => current,
          targetPhoto: progressQaNegativePhoto,
        );
        final old = edge
            ? c.post(
                Uri.parse('$origin/functions/v1/noura-progress-photo-read'),
                body: jsonEncode({
                  'owner_id': a,
                  'photo_id': progressQaNegativePhoto,
                }),
              )
            : c.get(object(progressQaNegativePhoto));
        final failed = expectLater(old, throwsA(isA<http.ClientException>()));
        await f.waitForHold();
        expect(f.holding, 'readAckHold');
        expect(calls, 1);
        current = false;
        expect(
          (await c.get(
            Uri.parse(
              '$origin/storage/v1/object/progress-private/$b/$progressQaNegativePhoto.jpg',
            ),
          )).statusCode,
          200,
        );
        f.releaseHold();
        await failed;
        expect(calls, 2);
        expect(f.holding, isNull);
        expect(
          f.events,
          contains('read_completion_released:scopeCurrent=false'),
        );
        expect(f.releaseHold, throwsStateError);
        c.close();
        f.dispose();
      },
    );
  }
  for (final abort in [false, true]) {
    test(
      'real SDK upload prefix held; ${abort ? 'abort' : 'release'} exactly original stream once',
      () async {
        final f = faults();
        final wire = _StreamingWire();
        final c = f.wrap(wire);
        final sdk = SupabaseClient(
          origin,
          'sb_publishable_SYNTHETIC',
          httpClient: c,
          accessToken: () async => 'synthetic',
        );
        addTearDown(sdk.dispose);
        f.arm(
          ProgressQaFault.uploadBodyHold,
          actor: a,
          isCurrent: () => true,
          targetPhoto: progressQaRacePhoto,
        );
        final upload = sdk.storage
            .from('progress-private')
            .uploadBinary(
              '$a/$progressQaRacePhoto.jpg',
              progressQaFixtureJpeg(),
              fileOptions: const FileOptions(
                contentType: 'image/jpeg',
                cacheControl: '0',
              ),
              retryAttempts: 0,
            );
        final done = abort
            ? expectLater(upload, throwsA(anything))
            : upload.then<void>((_) {});
        await f.waitForHold();
        await wire.prefix.future;
        final prefixBytes = wire.bytes;
        expect(prefixBytes, inInclusiveRange(1, 128));
        expect(wire.calls, 1);
        expect(f.ackInFlight, isTrue);
        if (abort) {
          f.disarm();
        } else {
          f.releaseHold();
        }
        await done;
        expect(wire.calls, 1);
        expect(wire.bytes, abort ? prefixBytes : greaterThan(633));
        expect(f.holding, isNull);
        f.dispose();
      },
    );
  }
  for (final ready in [false, true]) {
    test(
      'finalize fault drops only exact actual ready v3 and blocks one subsequent inspect ready=$ready',
      () async {
        final f = faults();
        var calls = 0;
        final c = f.wrap(
          MockClient((_) async {
            calls++;
            return http.Response(
              jsonEncode({
                'photo_id': progressQaNegativePhoto,
                'owner_id': a,
                'state': ready ? 'ready' : 'uploading',
                'version': ready ? 3 : 2,
              }),
              200,
            );
          }),
        );
        f.arm(
          ProgressQaFault.finalizeAck,
          actor: a,
          isCurrent: () => true,
          targetPhoto: progressQaNegativePhoto,
        );
        Future<http.Response> inspect() => c.post(
          Uri.parse('$origin/rest/v1/rpc/sdk_photo_inspect'),
          body: jsonEncode({'p_photo': progressQaNegativePhoto}),
        );
        if (ready) {
          await expectLater(inspect(), throwsA(isA<http.ClientException>()));
        } else {
          final actual = await inspect();
          expect(jsonDecode(actual.body)['state'], 'uploading');
          expect(f.mode, ProgressQaFault.finalizeAck);
        }
        expect(calls, 1);
        expect(f.waitingToBlockInspect, ready);
        if (ready) {
          await expectLater(inspect(), throwsA(isA<http.ClientException>()));
          expect(calls, 1);
        }
        expect((await inspect()).statusCode, 200);
        expect(calls, 2);
        c.close();
        f.dispose();
      },
    );
  }
  test(
    'root QA busy/one-shot fence and unexpected allow stop further invocations',
    () async {
      final s = ProgressExtendedQaSession();
      final release = Completer<void>();
      var calls = 0;
      final first = s.invoke('A:copy', () async {
        calls++;
        await release.future;
      });
      await s.invoke('B:move', () async {
        calls++;
      });
      expect(calls, 1);
      release.complete();
      await first;
      await s.invoke('A:copy', () async {
        calls++;
      });
      expect(calls, 1);
      s.outcome('A:sign', ProgressQaProbeOutcome.unexpectedAllowed, 200, null);
      await s.invoke('A:upsert', () async {
        calls++;
      });
      expect(calls, 1);
      expect(s.halted, isTrue);
      s.dispose();
    },
  );
  test(
    'quota uses distinct concurrent IDs; requires postflight, cleanup never dispatches Storage',
    () async {
      final io = _ScenarioIo();
      final h = _Harness(io);
      addTearDown(h.close);
      expect(io.calls, 0);
      await expectLater(h.q.seedQuota(false), throwsStateError);
      expect(io.calls, 0);
      await h.q.seedQuota(true);
      expect(io.rows.length, 2);
      expect(io.journalOps, 0);
      io.parallel = true;
      await h.q.raceQuota(true);
      expect(io.concurrentHigh, 2);
      expect(io.rows.length, 3);
      expect(h.q.reports.last, contains('postflight required'));
      await h.q.cleanupQuota(true);
      expect(io.rows.values.every((r) => r['state'] == 'deleted'), isTrue);
      expect(io.storage, 0);
      expect(h.journal.loads, 0);
      final deletes = io.deletes;
      await h.q.cleanupQuota(true);
      expect(io.deletes, deletes);
    },
  );
  test(
    'cleanup refuses dispatched unknown writer and preserves same IDs',
    () async {
      final io = _ScenarioIo();
      final h = _Harness(io);
      addTearDown(h.close);
      await h.q.seedQuota(true);
      io.rows[progressQaQuotaPhotos.first]!['dispatched'] = true;
      await h.q.cleanupQuota(true);
      expect(io.deletes, 0);
      expect(io.storage, 0);
      expect(h.q.reports.last, contains('unknown_or_blocked'));
    },
  );
  test('scope replacement during calendar blocks all reserve calls', () async {
    final io = _ScenarioIo();
    final h = _Harness(io);
    addTearDown(h.close);
    h.current = false;
    await expectLater(h.q.seedQuota(true), throwsStateError);
    expect(io.calls, 0);
  });
  test(
    'unknown seed preserves ordinary journal and reconciles same ID without resend',
    () async {
      final io = _ScenarioIo()..failBegin = true;
      final h = _Harness(io);
      addTearDown(h.close);
      await h.q.seedNegative(true);
      expect(h.journal.pending?.photoId, progressQaNegativePhoto);
      expect(io.storage, 0);
      final before = io.calls;
      await expectLater(h.q.seedNegative(true), throwsStateError);
      expect(io.calls, before);
      await h.q.reconcileSeed(true);
      expect(io.calls, before + 1);
      expect(h.journal.pending?.photoId, progressQaNegativePhoto);
      expect(io.storage, 0);
    },
  );
  test(
    'single confirmed bounded race deletes while actual SDK body is held without UI timing',
    () async {
      final io = _ScenarioIo();
      final h = _Harness(io);
      addTearDown(h.close);
      io.uploadFaults = h.f;
      await h.q.boundedRace(true);
      expect(io.storage, 1);
      expect(io.deletes, 1);
      expect(io.rows[progressQaRacePhoto]!['state'], 'delete_pending');
      expect(io.rows[progressQaRacePhoto]!['writer_settled'], isNot(true));
      expect(h.q.reports.last, contains('preserve pending/slot'));
      await expectLater(h.q.boundedRace(true), throwsStateError);
      expect(io.storage, 1);
    },
  );
  test(
    'unknown combined delete preserves original held writer and never releases a replacement upload',
    () async {
      final io = _ScenarioIo()..failDelete = true;
      final h = _Harness(io);
      addTearDown(h.close);
      io.uploadFaults = h.f;
      await h.q.boundedRace(true);
      expect(h.q.reports.last, contains('unknown_or_blocked'));
      expect(io.storage, 1);
      expect(h.f.holding, 'uploadBodyHold');
      expect(
        h.f.events.where((e) => e.startsWith('release_requested:')),
        isEmpty,
      );
      expect(io.rows[progressQaRacePhoto]!['state'], 'uploading');
    },
  );
  test(
    'scenario delete runs while original SDK stream held; pending writer is not force settled',
    () async {
      final io = _ScenarioIo();
      final h = _Harness(io);
      addTearDown(h.close);
      io.uploadFaults = h.f;
      await h.q.startRace(true);
      expect(h.f.holding, 'uploadBodyHold');
      expect(io.storage, 1);
      await h.q.deleteRace(true);
      expect(io.rows[progressQaRacePhoto]!['state'], 'delete_pending');
      expect(h.f.holding, 'uploadBodyHold');
      await h.q.releaseRace(true);
      expect(io.storage, 1);
      expect(io.deletes, 1);
      expect(h.journal.loads, 0);
      expect(io.rows[progressQaRacePhoto]!['writer_settled'], isNot(true));
      expect(
        h.q.reports.last,
        contains('unsettled writer must retain pending'),
      );
    },
  );
}

class _StreamingWire extends http.BaseClient {
  int calls = 0, bytes = 0;
  final prefix = Completer<void>();
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    calls++;
    await for (final chunk in request.finalize()) {
      bytes += chunk.length;
      if (!prefix.isCompleted) prefix.complete();
    }
    return http.StreamedResponse(
      Stream.value(utf8.encode('{"Key":"progress-private/synthetic"}')),
      200,
      headers: {'content-type': 'application/json'},
    );
  }
}

class _Journal implements ProgressPhotoJournal {
  int loads = 0;
  ProgressPhotoIntent? pending;
  @override
  bool get isDurable => true;
  @override
  Future<ProgressPhotoIntent?> load(String backend, String owner) async {
    loads++;
    return pending;
  }

  @override
  Future<void> stageOnce(
    ProgressPhotoIntent intent, {
    required bool Function() isCurrent,
  }) async {
    if (!isCurrent() || pending != null) throw StateError('closed journal');
    pending = intent;
  }

  @override
  Future<void> retireApplied(
    ProgressPhotoIntent intent,
    ProgressPhotoUploadResult result, {
    required bool Function() isCurrent,
  }) async {
    if (!isCurrent() ||
        !result.retires(intent) ||
        pending?.sameAs(intent) != true) {
      throw StateError('unproved retire');
    }
    pending = null;
  }
}

class _Harness {
  _Harness(_ScenarioIo io) {
    scope = ProgressSessionScope(ownerId: a, isCurrent: () => current);
    q = ProgressCandidateQaScenarios.forSyntheticTests(
      backend: origin,
      scope: scope,
      io: io,
      journal: journal,
      currentScope: () => current ? scope : null,
      faults: f,
      calendarFor: (scope) async {
        final now = DateTime.now().toUtc();
        return ProgressCalendar(
          scope: scope,
          today: ProgressDate.parse('2026-12-12'),
          timezone: 'UTC',
          preferenceVersion: 1,
          observedAtUtc: now.subtract(const Duration(seconds: 1)),
          expiresAtUtc: now.add(const Duration(minutes: 1)),
        );
      },
    );
  }
  bool current = true;
  final journal = _Journal();
  final f = faults();
  late final ProgressSessionScope scope;
  late final ProgressCandidateQaScenarios q;
  Future<void> close() async {
    await q.close();
    f.dispose();
  }
}

class _ScenarioIo implements ProgressDirectPhotoIo {
  bool failDelete = false;
  final rows = <String, Map<String, dynamic>>{};
  int calls = 0,
      storage = 0,
      deletes = 0,
      journalOps = 0,
      concurrent = 0,
      concurrentHigh = 0;
  bool parallel = false;
  bool failBegin = false;
  ProgressCandidateFaults? uploadFaults;
  final both = Completer<void>();
  static const proof =
      'STORAGE_CATALOG_AND_ACCESS_REVOCATION_NOT_PROVIDER_BYTE_ERASURE';
  @override
  Future<Map<String, dynamic>?> rpc(
    ProgressSessionScope scope,
    String name,
    Map<String, dynamic> fields,
  ) async {
    calls++;
    final id = fields['p_photo'] as String;
    if (name == 'sdk_photo_inspect') {
      return rows[id] == null ? null : Map.of(rows[id]!);
    }
    if (name == 'sdk_photo_reserve') {
      if (parallel) {
        concurrent++;
        if (concurrent > concurrentHigh) {
          concurrentHigh = concurrent;
        }
        if (concurrent == 2) both.complete();
        await both.future;
      }
      try {
        if (rows.length >= 3) throw StateError('quota');
        return rows[id] = {
          'photo_id': id,
          'owner_id': a,
          'proof_scope': proof,
          'state': 'reserved',
          'version': 1,
          'dispatched': false,
          'object_present': false,
          'delete_command': null,
        };
      } finally {
        if (parallel) concurrent--;
      }
    }
    if (name == 'sdk_photo_begin') {
      if (failBegin) throw StateError('lost begin response');
      rows[id]!.addAll({
        'state': 'uploading',
        'version': 2,
        'dispatched': true,
      });
      return {'photo_id': id, 'dispatch_allowed': true};
    }
    if (name == 'sdk_photo_delete') {
      if (failDelete) throw StateError('synthetic unknown delete reply');
      deletes++;
      final r = rows[id]!;
      final race = id == progressQaRacePhoto;
      expect(fields['p_expected'], race ? 2 : 1);
      r.addAll({
        'state': race ? 'delete_pending' : 'deleted',
        'version': 3,
        'absence_verified': !race,
        'delete_command': fields['p_command'],
        'delete_base': race ? 2 : 1,
      });
      return Map.of(r);
    }
    throw StateError('unexpected RPC');
  }

  @override
  Future<void> upload(
    ProgressSessionScope scope,
    String path,
    Uint8List jpeg,
  ) async {
    storage++;
    if (uploadFaults != null) {
      final sdk = SupabaseClient(
        origin,
        'sb_publishable_SYNTHETIC',
        httpClient: uploadFaults!.wrap(_StreamingWire()),
        accessToken: () async => 'synthetic',
      );
      try {
        await sdk.storage
            .from('progress-private')
            .uploadBinary(
              path,
              jpeg,
              fileOptions: const FileOptions(contentType: 'image/jpeg'),
              retryAttempts: 0,
            );
      } finally {
        await sdk.dispose();
      }
      return;
    }
    throw StateError('unexpected upload');
  }

  @override
  Future<void> remove(ProgressSessionScope scope, String path) async {
    storage++;
    throw StateError('unexpected remove');
  }

  @override
  Future<Uint8List> download(ProgressSessionScope scope, String path) async {
    storage++;
    throw StateError('unexpected download');
  }

  @override
  void dispose() {}
}
