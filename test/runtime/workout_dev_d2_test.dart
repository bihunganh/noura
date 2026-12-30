import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/config/supabase_config.dart';
import 'package:noura/dev/workout_runtime_binding.dart';
import 'package:noura/features/workout/application/workout_history_controller.dart';
import 'package:noura/features/workout/application/workout_server_preview.dart';
import 'package:noura/features/workout/application/workout_session_controller.dart';
import 'package:noura/features/workout/application/workout_session_draft.dart';
import 'package:noura/features/workout/application/workout_set_input.dart';
import 'package:noura/features/workout/data/sqlite_workout_command_store.dart';
import 'package:noura/features/workout/data/supabase_workout_read_gateway.dart';
import 'package:noura/features/workout/data/supabase_workout_session_source.dart';
import 'package:noura/features/workout/data/supabase_workout_timezone_gateway.dart';
import 'package:noura/features/workout/data/supabase_workout_write_gateway.dart';
import 'package:noura/features/workout/data/workout_pending_codec.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:noura/features/workout/domain/workout_summary.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Explicit live DEV run only. Never part of a normal Flutter test invocation.
/// Test credentials enter the SDK from process memory; never log exceptions,
/// requests, session objects, bearer credentials or refresh tokens.
void main() {
  test(
    'D2 signed JWT adapters, isolation, atomic replay, races and revocation',
    () async {
      final env = Platform.environment;
      final dir = Directory(env['NOURA_M2_RUN_DIR']!);
      final cfg =
          jsonDecode(
                await File('${dir.path}/client-config.json').readAsString(),
              )
              as Map;
      final config = SupabaseConfig(
        url: cfg['SUPABASE_URL'] as String,
        publishableKey: cfg['SUPABASE_PUBLISHABLE_KEY'] as String,
      );
      if (!config.isValid ||
          config.normalizedUrl != WorkoutRuntimeBinding.projectUrl) {
        throw StateError('Unapproved target');
      }
      final manifestFile = File('${dir.path}/d2-run-manifest.json');
      if (await manifestFile.exists()) {
        throw StateError(
          'Existing run must be reconciled explicitly, never resent',
        );
      }
      final checks = <Map<String, Object?>>[];
      final ids = <String>[];
      final commands = <Map<String, Object?>>[];
      final clients = <SupabaseClient>[];
      final sources = <SupabaseWorkoutSessionSource>[];
      final readers = <SupabaseWorkoutReadGateway>[];
      final writers = <SupabaseWorkoutWriteGateway>[];
      final rest = <PostgrestClient>[];
      SqliteWorkoutCommandStore? store;
      WorkoutSessionController? controller;
      final run = <String, Object?>{
        'run_id': cfg['NOURA_WORKOUT_RUN_ID'],
        'project': WorkoutRuntimeBinding.projectId,
        'state': 'preflight',
        'allocated_ids': ids,
        'commands': commands,
        'retired': false,
        'cleanup_authorized_scope':
            'only exact newly allocated test rows; no existing data',
      };
      var phase = 'login';
      Future<void> journalTail = Future<void>.value();
      Future<void> journal() {
        final text = jsonEncode(run);
        return journalTail = journalTail.then((_) async {
          await manifestFile.writeAsString(text, flush: true);
        });
      }

      String allocate() {
        final id = newWorkoutUuid();
        ids.add(id);
        return id;
      }

      void check(String name, bool pass) {
        if (!pass) throw StateError('Assertion failed: $name');
        checks.add({'name': name, 'status': 'PASS'});
        // Labels only, never raw Auth/SQL payload or confirmation capabilities.
        // ignore: avoid_print
        print('D2 PASS: $name');
      }

      Future<void> denied(
        String name,
        Future<Object?> Function() action,
      ) async {
        var code = '';
        try {
          await action();
        } on PostgrestException catch (e) {
          code = e.code ?? '';
        }
        check(name, code == '42501');
      }

      try {
        final expected =
            jsonDecode(
                  await File('${dir.path}/auth-preflight.json').readAsString(),
                )
                as Map;
        check(
          'readonly candidate preflight already passed',
          expected['status'] == 'PASS_READONLY_LOGIN_PROBE',
        );
        for (final role in ['A', 'B']) {
          final client = SupabaseClient(
            config.normalizedUrl,
            config.normalizedPublishableKey,
            authOptions: const AuthClientOptions(autoRefreshToken: false),
          );
          clients.add(client);
          await client.auth.signInWithPassword(
            email: env['NOURA_M2_${role}_EMAIL']!,
            password: env['NOURA_M2_${role}_PASSWORD']!,
          );
          final uid = (await client.auth.getUser()).user!.id;
          check(
            'SDK $role owner matches verified candidate',
            uid == (expected['accounts'] as Map)[role]['owner_id'],
          );
          final profile = await client
              .from('profiles')
              .select('id,nickname,onboarding_completed_at')
              .eq('id', uid)
              .single();
          check(
            'SDK $role complete profile',
            profile['id'] == uid &&
                profile['onboarding_completed_at'] != null &&
                profile['nickname'] is String,
          );
          check(
            'SDK $role has no previous Workout rows',
            (await client.from('workout_sessions').select('id').limit(1))
                .isEmpty,
          );
          final source = SupabaseWorkoutSessionSource(client);
          sources.add(source);
          for (var i = 0; i < 100 && source.identity == null; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
          check('SDK $role source ready', source.identity?.ownerId == uid);
          final reader = SupabaseWorkoutReadGateway(
            config: config,
            source: source,
          );
          readers.add(reader);
          writers.add(
            SupabaseWorkoutWriteGateway(
              config: config,
              source: source,
              reader: reader,
            ),
          );
          rest.add(
            PostgrestClient(
              '${config.normalizedUrl}/rest/v1',
              headers: {
                'apikey': config.normalizedPublishableKey,
                'Authorization':
                    'Bearer ${source.capture(source.identity!).accessToken}',
              },
              retryEnabled: false,
            ),
          );
        }
        final a = sources[0].identity!, b = sources[1].identity!;
        final binding = WorkoutRuntimeBinding(
          config: config,
          runId: cfg['NOURA_WORKOUT_RUN_ID'] as String,
          ownerA: a.ownerId,
          ownerB: b.ownerId,
          timezoneIana: 'Asia/Ho_Chi_Minh',
          testUseConfirmed: true,
        );
        final http = HttpClient();
        try {
          final request = await http.postUrl(
            Uri.parse('http://127.0.0.1:8895/binding'),
          );
          request.headers.contentType = ContentType.json;
          request.headers.set('Origin', 'http://127.0.0.1:8894');
          final bindingBytes = utf8.encode(jsonEncode(binding.toJson()));
          request.contentLength = bindingBytes.length;
          request.add(bindingBytes);
          final response = await request.close();
          await response.drain<void>();
          check(
            'immutable UID pair acknowledged before writes',
            response.statusCode == 200 || response.statusCode == 201,
          );
        } finally {
          http.close(force: true);
        }
        run['binding'] = binding.toJson();
        await journal();
        phase = 'timezone';
        final timezone = SupabaseWorkoutTimezoneGateway(config: config);
        final prefA = await timezone.read(sources[0].capture(a));
        final prefB = await timezone.read(sources[1].capture(b));
        run['preferences_before'] = [
          {
            'owner': a.ownerId,
            'zone': prefA.timezoneIana,
            'version': prefA.version,
          },
          {
            'owner': b.ownerId,
            'zone': prefB.timezoneIana,
            'version': prefB.version,
          },
        ];
        await journal();
        check(
          'A default reconciled and B still unconfigured',
          prefA.timezoneIana == 'Asia/Ho_Chi_Minh' &&
              prefA.version == 1 &&
              !prefB.configured &&
              prefB.version == 0,
        );
        // Previous run's A write was read back through a fresh signed SDK read;
        // never send it again merely because its original Future did not finish.
        check('A prior settings result reconciled without resend', true);
        final unchangedB = await timezone
            .read(sources[1].capture(b))
            .timeout(const Duration(seconds: 8));
        check(
          'A setting did not configure B',
          unchangedB.version == 0 && !unchangedB.configured,
        );
        run['phase'] = 'B-default-dispatch';
        await journal();
        WorkoutTimezonePreference savedB;
        try {
          savedB = await timezone
              .save(
                sources[1].capture(b),
                previous: prefB,
                timezoneIana: 'Asia/Ho_Chi_Minh',
              )
              .timeout(const Duration(seconds: 8));
        } on TimeoutException {
          // Explicit result reconciliation, NEVER retry the settings mutation.
          savedB = await timezone
              .read(sources[1].capture(b))
              .timeout(const Duration(seconds: 8));
          check(
            'B setting response reconciled after caller timeout',
            savedB.version == 1 && savedB.timezoneIana == 'Asia/Ho_Chi_Minh',
          );
        }
        check(
          'B explicit default configured',
          savedB.version == 1 && savedB.timezoneIana == 'Asia/Ho_Chi_Minh',
        );
        run['phase'] = 'calendar';
        await journal();
        final calendar = await timezone.readCalendar(
          sources[0].capture(a),
          'Asia/Ho_Chi_Minh',
        );
        final calendarB = await timezone.readCalendar(
          sources[1].capture(b),
          'Asia/Ho_Chi_Minh',
        );
        check(
          'real calendar dates agree in selected IANA zone',
          calendar.today.value == calendarB.today.value,
        );
        final day = calendar.today;
        run['date'] = day.value;
        await journal();
        final catalog = await clients[0]
            .from('workout_exercise_bases')
            .select(
              'exercise_id,id,basis_label,load_mode,allowed_sides,exercise:workout_exercises!inner(id,display_name,catalog_version,retired)',
            )
            .order('exercise_id');
        check('real JWT catalog exact member count', catalog.length == 4);
        final labels = {
          for (final row in catalog) row['exercise_id'] as String: row,
        };
        WorkoutExerciseDraft entry(
          String exercise,
          List<(String, String, WorkoutSetKind)> rows,
        ) {
          final row = labels[exercise]!;
          final ex = row['exercise'] as Map;
          final mode = WorkoutLoadMode.values.byName(
            row['load_mode'] as String,
          );
          return WorkoutExerciseDraft(
            entryId: allocate(),
            exerciseId: exercise,
            displayName: ex['display_name'] as String,
            basisId: row['id'] as String,
            side: WorkoutSide.bilateral,
            mode: mode,
            catalogVersion: ex['catalog_version'] as String,
            sets: [
              for (final t in rows)
                WorkoutSetInput(
                  id: allocate(),
                  mode: mode,
                  kind: t.$3,
                  performed: true,
                  loadText: t.$1,
                  repsText: t.$2,
                ),
            ],
          );
        }

        final ac = WorkoutSessionDraft(
          id: allocate(),
          date: day,
          timezoneIana: 'Asia/Ho_Chi_Minh',
          createdAt: DateTime.now().toUtc(),
          title: 'M2 D2 ${cfg['NOURA_WORKOUT_RUN_ID']}',
          exercises: [
            entry('noura-ex-bench-barbell-v1', [
              ('80', '8', WorkoutSetKind.working),
              ('80', '10', WorkoutSetKind.working),
              ('85', '5', WorkoutSetKind.working),
              ('20', '10', WorkoutSetKind.warmup),
            ]),
            entry('noura-ex-squat-barbell-v1', [
              ('40', '5', WorkoutSetKind.working),
              ('40', '5', WorkoutSetKind.working),
            ]),
          ],
        );
        run['primary_session_id'] = ac.id;
        await journal();
        sqfliteFfiInit();
        store = SqliteWorkoutCommandStore(
          open: () => databaseFactoryFfi.openDatabase(
            '${dir.path}/d2-pending.sqlite',
            options: OpenDatabaseOptions(
              version: 1,
              onConfigure: SqliteWorkoutCommandStore.configure,
              onCreate: (db, _) => SqliteWorkoutCommandStore.createSchema(db),
            ),
          ),
        );
        controller = WorkoutSessionController(
          gateway: writers[0],
          store: store,
          newId: allocate,
          todayForTimezone: (_) => day,
        );
        await controller.activate(a);
        check(
          'real controller durable queue ready',
          controller.state.phase == WorkoutSessionPhase.ready,
        );
        check('primary draft edit accepted', controller.edit(ac));
        final local = controller.preview(target: WorkoutStatus.completed)!;
        commands.add({
          'key': local.command.key,
          'session': ac.id,
          'owner': a.ownerId,
          'kind': 'primary-controller',
        });
        await journal();
        final reviewed = await controller.requestServerPreview(local);
        check(
          'server preview accepted, no parent yet',
          reviewed != null &&
              (await clients[0]
                      .from('workout_sessions')
                      .select('id')
                      .eq('id', ac.id))
                  .isEmpty,
        );
        phase = 'primary-confirm';
        check(
          'controller confirms through actual SDK',
          await controller.confirm(reviewed!),
        );
        final first = controller.state.result!;
        check(
          'durable pending cleared only on exact receipt',
          await store.load(a.ownerId) == null && first.saved.version == 1,
        );
        Future<WorkoutSummary> summary({String? exercise}) async {
          final page = await readers[0].readPage(
            identity: a,
            scope: WorkoutHistoryScope(exerciseId: exercise),
            limit: 50,
            cursor: null,
            snapshotId: null,
          );
          check(
            'history complete snapshot boundary',
            page.nextCursor == null &&
                page.totalSessions == page.sessions.length,
          );
          if (exercise != null) {
            check(
              'exercise filter retains whole session',
              page.sessions.single.exercises.length == 2,
            );
          }
          return WorkoutSummary.calculate(
            ownerId: a.ownerId,
            sessions: page.sessions,
            sessionId: ac.id,
            exerciseId: exercise,
          );
        }

        final all = await summary();
        check(
          'AC-W1 server wire 2265/5 working',
          all.workingSets == 5 && all.externalVolumeDecimal == '2265.00',
        );
        final bench = await summary(exercise: 'noura-ex-bench-barbell-v1');
        final best = bench.perExercise.values.single.best.set;
        check(
          'AC-W2 bench 1865/3/PR85x5',
          bench.workingSets == 3 &&
              bench.externalVolumeDecimal == '1865.00' &&
              best.load!.decimal == '85.00' &&
              best.reps == 5,
        );
        final originalProof = reviewed.confirmation!;
        final replay = await writers[0].saveConfirmed(
          a,
          local.command,
          originalProof,
        );
        check(
          'exact repeat is immutable replay',
          replay.replayed &&
              replay.saved.version == 1 &&
              jsonEncode(replay.saved.draft.toJson()) ==
                  local.command.payloadJson,
        );
        phase = 'permissions';
        for (final table in [
          'workout_sessions',
          'workout_session_exercises',
          'workout_sets',
        ]) {
          final field = table == 'workout_sessions' ? 'id' : 'session_id';
          check(
            'B cannot table-read A $table',
            (await clients[1].from(table).select('id').eq(field, ac.id))
                .isEmpty,
          );
        }
        var blocked = false;
        try {
          await readers[1].load(b, ac.id);
        } on WorkoutReadFailure {
          blocked = true;
        }
        check('B snapshot cannot load A', blocked);
        check(
          'B scoped receipt absent',
          await writers[1].lookupAppliedReceipt(b, local.command) == null,
        );
        final wrongProof = WorkoutServerConfirmation.fromJson({
          ...originalProof.toJson(),
          'token': allocate(),
        });
        await journal();
        blocked = false;
        try {
          await writers[0].saveConfirmed(a, local.command, wrongProof);
        } on WorkoutWriteFailure {
          blocked = true;
        }
        check('wrong proof for applied key stays ambiguous', blocked);
        final directId = allocate();
        await journal();
        await denied(
          'authenticated direct parent insert denied',
          () => clients[0].from('workout_sessions').insert({
            'id': directId,
            'owner_id': a.ownerId,
            'workout_date': day.value,
            'timezone_iana': 'Asia/Ho_Chi_Minh',
            'title': 'D2 forbidden',
            'status': 'draft',
            'version': 1,
          }),
        );
        await denied(
          'authenticated direct parent update denied',
          () => clients[0]
              .from('workout_sessions')
              .update({'title': 'Forbidden edit'})
              .eq('id', ac.id),
        );
        await denied(
          'authenticated direct parent delete denied',
          () => clients[0].from('workout_sessions').delete().eq('id', ac.id),
        );
        final forbiddenChild = allocate();
        await journal();
        await denied(
          'authenticated direct child insert denied',
          () => clients[0].from('workout_sets').insert({'id': forbiddenChild}),
        );
        check(
          'forbidden direct DML preserved exact parent',
          (await readers[0].load(a, ac.id)).version == 1,
        );
        WorkoutSaveCommand command(
          WorkoutSessionDraft draft,
          int version, {
          WorkoutStatus status = WorkoutStatus.completed,
        }) {
          final key = allocate();
          commands.add({
            'key': key,
            'session': draft.id,
            'owner': a.ownerId,
            'kind': 'sdk',
            'expected_version': version,
          });
          return WorkoutSaveCommand.restore(
            key: key,
            draft: draft,
            expectedVersion: version,
            status: status,
            contractVersion: workoutServerContractVersion,
          );
        }

        Future<WorkoutSaveResult> execute(
          WorkoutSaveCommand c,
          WorkoutServerConfirmation p,
        ) async {
          await journal();
          final file = File('${dir.path}/wire-pending-${c.key}.json');
          if (await file.exists()) {
            throw StateError('Existing unresolved journal entry');
          }
          await file.writeAsString(
            jsonEncode({
              'state': 'pending',
              'command': WorkoutPendingCodec.encode(
                WorkoutPendingCommand(a.ownerId, c, confirmation: p),
              ),
            }),
            flush: true,
          );
          try {
            final result = await writers[0].saveConfirmed(a, c, p);
            await file.writeAsString(
              jsonEncode({
                'state': 'applied',
                'command_key': c.key,
                'session': c.draft.id,
                'version': result.saved.version,
              }),
              flush: true,
            );
            return result;
          } on WorkoutSaveRejected {
            await file.writeAsString(
              jsonEncode({'state': 'known_not_applied', 'command_key': c.key}),
              flush: true,
            );
            rethrow;
          }
        }

        phase = 'race';
        final c1 = command(first.saved.draft, 1),
            c2 = command(first.saved.draft, 1);
        await journal();
        final p1 = (await writers[0].preview(a, c1)).confirmation,
            p2 = (await writers[0].preview(a, c2)).confirmation;
        Future<Object> outcome(
          WorkoutSaveCommand c,
          WorkoutServerConfirmation p,
        ) async {
          try {
            return await execute(c, p);
          } on WorkoutSaveRejected catch (e) {
            return e;
          }
        }

        final outcomes = await Future.wait([outcome(c1, p1), outcome(c2, p2)]);
        check(
          'two signed JWT keys same expected version one wins',
          outcomes.whereType<WorkoutSaveResult>().length == 1 &&
              outcomes.whereType<WorkoutSaveRejected>().length == 1 &&
              (await readers[0].load(a, ac.id)).version == 2,
        );
        check(
          'old receipt snapshot remains version1',
          (await writers[0].saveConfirmed(
                a,
                local.command,
                originalProof,
              )).saved.version ==
              1,
        );
        phase = 'validation';
        Future<void> rejectedPreview(
          String label,
          Map<String, dynamic> envelope,
        ) async {
          final key = allocate();
          commands.add({
            'key': key,
            'session': (envelope['draft'] as Map)['id'],
            'owner': a.ownerId,
            'kind': 'negative-preview',
          });
          await journal();
          final r = await rest[0].rpc(
            'preview_workout_session',
            params: {
              'p_command_key': key,
              'p_canonical_envelope': jsonEncode(envelope),
              'p_request_nonce': allocate(),
            },
          );
          check(
            label,
            r is Map &&
                r['outcome'] == 'rejected' &&
                r['known_not_applied'] == true,
          );
        }

        Map<String, dynamic> body() =>
            jsonDecode(local.command.canonicalJson) as Map<String, dynamic>;
        final invalid = body();
        (invalid['draft'] as Map)['owner_id'] = b.ownerId;
        await rejectedPreview('owner spoof field rejected', invalid);
        final fresh = ac.withExercises(ac.exercises);
        final current = command(fresh, 2);
        await journal();
        Map<String, dynamic> currentBody() =>
            jsonDecode(current.canonicalJson) as Map<String, dynamic>;
        var bad = currentBody();
        ((bad['draft'] as Map)['exercises'] as List)[0]['catalog_version'] =
            'not-current';
        await rejectedPreview('stale catalog revision rejected', bad);
        bad = currentBody();
        (bad['draft'] as Map)['date'] = WorkoutDate.parse(
          day.calendar
              .add(const Duration(days: 1))
              .toIso8601String()
              .substring(0, 10),
        ).value;
        await rejectedPreview('future date rejected', bad);
        bad = currentBody();
        (((bad['draft'] as Map)['exercises'] as List)[0]['sets']
                as List)[0]['reps'] =
            1.5;
        await rejectedPreview('fractional reps rejected on server', bad);
        bad = currentBody();
        (((bad['draft'] as Map)['exercises'] as List)[0]['sets']
                as List)[0]['load'] =
            '1000.01';
        await rejectedPreview('hard kg cap rejected on server', bad);
        check(
          'negative previews did not update parent',
          (await readers[0].load(a, ac.id)).version == 2,
        );
        final warningDraft = WorkoutSessionDraft(
          id: allocate(),
          date: day,
          timezoneIana: 'Asia/Ho_Chi_Minh',
          createdAt: DateTime.now().toUtc(),
          title: 'D2 warning cancel',
          exercises: [
            entry('noura-ex-bench-barbell-v1', [
              ('300.01', '31', WorkoutSetKind.working),
            ]),
          ],
        );
        final warning = command(warningDraft, 0);
        await journal();
        final wp = await writers[0].preview(a, warning);
        check(
          'real warning tuples match client',
          wp.warnings.map((x) => x.code).toSet().containsAll({
            'load_high',
            'reps_high',
          }),
        );
        check(
          'cancel preview created no business session',
          (await clients[0]
                  .from('workout_sessions')
                  .select('id')
                  .eq('id', warningDraft.id))
              .isEmpty,
        );
        phase = 'refresh';
        await clients[0].auth.refreshSession();
        await Future<void>.delayed(const Duration(milliseconds: 50));
        check(
          'SDK refresh preserves owner-bound identity',
          identical(a, sources[0].identity),
        );
        await timezone.readCalendar(sources[0].capture(a), 'Asia/Ho_Chi_Minh');
        check('refreshed signed JWT can read calendar', true);
        phase = 'revocation';
        final oldAccess = sources[0].capture(a).accessToken;
        final revokedRest = PostgrestClient(
          '${config.normalizedUrl}/rest/v1',
          headers: {
            'apikey': config.normalizedPublishableKey,
            'Authorization': 'Bearer $oldAccess',
          },
          retryEnabled: false,
        );
        try {
          await clients[0].auth.signOut(scope: SignOutScope.local);
          await denied(
            'revoked real session rejects old signed JWT receipt',
            () => revokedRest.rpc(
              'lookup_workout_receipt',
              params: {
                'p_command_key': local.command.key,
                'p_canonical_envelope': local.command.canonicalJson,
                'p_request_nonce': newWorkoutUuid(),
              },
            ),
          );
        } finally {
          await revokedRest.dispose();
        }
        check(
          'local SDK auth source locked after signout',
          sources[0].identity == null,
        );
        check(
          'no unresolved primary pending',
          await store.load(a.ownerId) == null,
        );
        for (final file in dir.listSync().whereType<File>().where(
          (f) => f.path.contains('wire-pending-'),
        )) {
          check(
            'wire command settled',
            (jsonDecode(await file.readAsString()) as Map)['state'] !=
                'pending',
          );
        }
        run['state'] = 'PASS_D2_CORE_JWT_API';
        run['primary_final_version'] = 2;
        await journal();
        await File('${dir.path}/d2-result.json').writeAsString(
          jsonEncode({
            'status': 'PASS_D2_CORE_JWT_API',
            'checks': checks,
            'native_tested': false,
            'configured_timebox_inactivity_single_session_tested': false,
            'challenge_expiry_wallclock_tested': false,
            'owner_purpose':
                'existing approved accounts; old Nutrition/profile data preserved',
            'retained_test_data': true,
          }),
          flush: true,
        );
      } catch (error) {
        run['state'] = 'BLOCKED_D2';
        run['failed_phase'] = phase;
        await journal();
        await File('${dir.path}/d2-result.json').writeAsString(
          jsonEncode({
            'status': 'BLOCKED_D2',
            'phase': phase,
            'checks': checks,
            'failure_type': error.runtimeType.toString(),
            if (error is PostgrestException) 'sqlstate': error.code,
            'ambiguous_pending_must_be_preserved': true,
          }),
          flush: true,
        );
        throw StateError(
          'D2 stopped at $phase; see sanitized result, preserve pending and exact run IDs.',
        );
      } finally {
        controller?.dispose();
        await store?.close();
        for (final writer in writers) {
          writer.dispose();
        }
        for (final reader in readers) {
          reader.dispose();
        }
        for (final source in sources) {
          source.dispose();
        }
        for (final client in rest) {
          await client.dispose().timeout(const Duration(seconds: 4));
        }
        for (final client in clients) {
          try {
            await client.auth.signOut(scope: SignOutScope.local);
          } catch (_) {}
          await client.dispose().timeout(const Duration(seconds: 4));
        }
      }
    },
    skip: Platform.environment['NOURA_M2_RUN_D2'] != 'approved',
    timeout: const Timeout(Duration(minutes: 8)),
  );
}
