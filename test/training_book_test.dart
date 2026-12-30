import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:noura/features/workout/planner/book.dart';
import 'package:noura/features/workout/planner/calendar_engine.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show SupabaseClient, AuthClientOptions;

const _template = PlanTemplate(
  id: 'push',
  name: 'Push A',
  moves: [
    PlanMove(
      exerciseId: 'bench',
      basisId: 'bar',
      side: WorkoutSide.bilateral,
      name: 'Bench',
      note: 'A private note',
      rest: 60,
      group: 'B',
      drop: true,
    ),
  ],
);
const _program = PlanProgram(
  id: 'ppl',
  name: 'PPL',
  days: ['push', null, null, null, null, null, null],
);
const _calendar = <String, dynamic>{
  'rules': [
    {
      'id': 'series',
      'first': '2026-12-21',
      'minute': 1080,
      'title': 'Push A',
      'templateId': 'push',
      'group': 'ppl',
      'reminder': 30,
    },
  ],
};
const _slot = 'series@2026-12-21';
const _ownerA = '00000000-0000-4000-8000-000000000001';
const _ownerB = '00000000-0000-4000-8000-000000000002';
Map<String, dynamic> _remote(
  int revision, {
  String owner = _ownerA,
  String title = 'Remote',
  Map<String, dynamic>? payload,
}) => {
  'owner_id': owner,
  'revision': revision,
  'payload':
      payload ??
      {
        'templates': [
          {..._template.toJson(), 'name': title},
        ],
        'programs': [_program.toJson()],
        'calendar': _calendar,
        'settings': {'weekly': true},
      },
};
typedef _Call = ({
  String path,
  String? auth,
  Map<String, dynamic> body,
  Map<String, String> query,
});
typedef _Response = ({int status, Object data});
_Response _ok(Object data) => (status: 200, data: data);

void main() {
  late Directory dir;
  late String path;
  late Database db;
  late HttpServer server;
  late SupabaseClient client;
  late List<_Call> calls;
  late FutureOr<_Response> Function(_Call) respond;
  Future<void> login(String owner, String fakeToken) =>
      client.auth.setInitialSession(
        jsonEncode({
          'access_token': fakeToken,
          'token_type': 'bearer',
          'user': {'id': owner},
        }),
      );
  Future<Database> openDb() => databaseFactoryFfi.openDatabase(
    path,
    options: OpenDatabaseOptions(
      version: 1,
      onCreate: (db, _) => db.execute(
        'CREATE TABLE plans (owner TEXT NOT NULL, item TEXT NOT NULL, payload TEXT NOT NULL, PRIMARY KEY(owner,item))',
      ),
    ),
  );
  Future<PlanBook> open(String owner, {bool remote = false}) async {
    final captured = client.auth.currentSession;
    final b = PlanBook(
      owner,
      database: db,
      client: remote ? client : null,
      valid: () =>
          !remote ||
          identical(client.auth.currentSession, captured) &&
              captured?.user.id == owner,
    );
    addTearDown(b.dispose);
    await b.load();
    return b;
  }

  Future<void> reopenDb() async {
    await db.close();
    db = await openDb();
  }

  setUp(() async {
    sqfliteFfiInit();
    dir = await Directory.systemTemp.createTemp('noura-plan-test-');
    path = '${dir.path}/fixture.db';
    db = await openDb();
    calls = [];
    respond = (_) => _ok([]);
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final raw = await utf8.decoder.bind(req).join();
      final _Call call = (
        path: req.uri.path,
        auth: req.headers.value('authorization'),
        body: raw.isEmpty
            ? <String, dynamic>{}
            : jsonDecode(raw) as Map<String, dynamic>,
        query: req.uri.queryParameters,
      );
      calls.add(call);
      final reply = await respond(call);
      req.response.statusCode = reply.status;
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode(reply.data));
      await req.response.close();
    });
    client = SupabaseClient(
      'http://127.0.0.1:${server.port}',
      'synthetic-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    await login(_ownerA, 'synthetic-token-a');
  });
  tearDown(() async {
    await client.dispose();
    await server.close(force: true);
    await db.close();
    await databaseFactoryFfi.deleteDatabase(path);
    await dir.delete();
  });
  test(
    'file-backed A B A reopen isolates templates, weekly exceptions, settings and extra set details',
    () async {
      final a = await open(_ownerA);
      expect(a.ready, isTrue);
      await a.savePreset([_template], _program);
      await a.saveCalendar(_calendar);
      await a.preferences({'enabled': true, 'weekly': true});
      a.live('same-session').addAll({
        'slot': _slot,
        'seconds': 137,
        'sets': {
          'one': {'rir': 2, 'rpe': 8.5, 'drop': true},
        },
      });
      await a.saveLive('same-session');
      await a.complete('same-session');
      a.revoke();
      await reopenDb();
      final b = await open(_ownerB);
      expect(b.templates, isEmpty);
      expect(b.programs, isEmpty);
      expect(b.settings, isEmpty);
      expect(b.calendar, isEmpty);
      expect(b.metadata('same-session'), isEmpty);
      b.live('same-session')['seconds'] = 28;
      await b.saveLive('same-session');
      b.revoke();
      await reopenDb();
      final a2 = await open(_ownerA);
      expect(a2.scope, isNot(b.scope));
      expect(a2.templates.single.toJson(), _template.toJson());
      expect(a2.programs.single.days, _program.days);
      expect(a2.settings['weekly'], isTrue);
      expect(a2.metadata('same-session')['seconds'], 137);
      expect(a2.metadata('same-session')['sets']['one']['rpe'], 8.5);
      expect(calendarById(a2.calendar, _slot)?.sessionId, 'same-session');
      expect(calendarById(a2.calendar, 'series@2026-12-28')?.done, isFalse);
      expect(calls, isEmpty);
    },
  );
  test(
    'invalid program cannot partially create a template or overwrite the cache',
    () async {
      final a = await open(_ownerA, remote: true);
      await expectLater(
        a.savePreset(
          [_template],
          const PlanProgram(
            id: 'id',
            name: 'bad',
            days: ['missing', null, null, null, null, null, null],
          ),
        ),
        throwsArgumentError,
      );
      expect(calls, hasLength(1));
      expect(a.templates, isEmpty);
      expect((await open(_ownerA)).programs, isEmpty);
    },
  );
  test(
    'owned read and serialized RPCs advance strictly by one and never send live RPE data',
    () async {
      respond = (r) => r.path.endsWith('/m6_training_plans')
          ? _ok([_remote(4)])
          : _ok((r.body['p_revision'] as int) + 1);
      final a = await open(_ownerA, remote: true);
      expect(a.templates.single.name, 'Remote');
      a.live('one')['private-local-note'] = 'only on device';
      await a.saveLive('one');
      await Future.wait([
        a.preferences({'after': true}),
        a.preferences({'onTime': false}),
      ]);
      expect(calls, hasLength(3));
      expect(calls.first.path, '/rest/v1/m6_training_plans');
      expect(calls.first.query['owner_id'], 'eq.$_ownerA');
      for (final call in calls) {
        expect(call.auth, 'Bearer synthetic-token-a');
      }
      for (final call in calls.skip(1)) {
        expect(call.path, '/rest/v1/rpc/save_m6_training_plan');
        expect(call.body['p_owner'], _ownerA);
        expect(jsonEncode(call.body), isNot(contains('only on device')));
      }
      expect(calls[1].body['p_revision'], 4);
      expect(calls[2].body['p_revision'], 5);
      expect(calls[2].body['p_payload']['settings'], {
        'after': true,
        'weekly': true,
        'onTime': false,
      });
      a.revoke();
      await reopenDb();
      final restored = await open(_ownerA);
      expect(restored.settings, {
        'after': true,
        'weekly': true,
        'onTime': false,
      });
      expect(restored.metadata('one')['private-local-note'], 'only on device');
      expect((await open(_ownerB)).templates, isEmpty);
    },
  );
  test(
    'revision conflict keeps last confirmed payload until authoritative refresh',
    () async {
      respond = (r) => r.path.endsWith('/m6_training_plans')
          ? _ok([_remote(2)])
          : (status: 409, data: {'message': 'stale', 'code': '23505'});
      final a = await open(_ownerA, remote: true);
      await expectLater(a.preferences({'pending': true}), throwsA(anything));
      expect(a.stale, isTrue);
      expect(a.settings.containsKey('pending'), isFalse);
      expect((await open(_ownerA)).settings.containsKey('pending'), isFalse);
      respond = (_) => _ok([_remote(3, title: 'Changed by another device')]);
      await a.refresh();
      expect(a.stale, isFalse);
      expect(a.templates.single.name, 'Changed by another device');
      expect(
        (await open(_ownerA)).templates.single.name,
        'Changed by another device',
      );
    },
  );
  test(
    'wrong revision receipt never reports a save or persists invented values',
    () async {
      respond = (r) =>
          r.path.endsWith('/m6_training_plans') ? _ok([_remote(7)]) : _ok(9);
      final a = await open(_ownerA, remote: true);
      await expectLater(a.preferences({'after': true}), throwsStateError);
      expect(a.stale, isTrue);
      expect(a.settings, {'weekly': true});
      expect((await open(_ownerA)).settings, {'weekly': true});
      expect(calls, hasLength(2));
    },
  );
  test(
    'owner mismatch, stale revision and missing remote row preserve prior cache',
    () async {
      respond = (_) => _ok([_remote(5)]);
      final a = await open(_ownerA, remote: true);
      for (final rows in [
        [_remote(6, owner: _ownerB, title: 'B')],
        [_remote(4, title: 'old')],
        [],
      ]) {
        respond = (_) => _ok(rows);
        await a.refresh();
        expect(a.stale, isTrue);
        expect(a.templates.single.name, 'Remote');
        expect((await open(_ownerA)).templates.single.name, 'Remote');
      }
    },
  );
  test('late read from old session is discarded after A B A sign-in', () async {
    final a = await open(_ownerA, remote: true);
    final requested = Completer<void>(), release = Completer<void>();
    respond = (r) async {
      requested.complete();
      await release.future;
      return _ok([_remote(2)]);
    };
    final pending = a.refresh();
    await requested.future;
    await login(_ownerB, 'synthetic-token-b');
    await login(_ownerA, 'synthetic-token-a2');
    release.complete();
    await pending;
    expect(a.active, isFalse);
    expect(a.templates, isEmpty);
    expect((await open(_ownerA)).templates, isEmpty);
    expect((await open(_ownerB)).templates, isEmpty);
  });
  test(
    'late success after session change cannot commit local data or send queued work',
    () async {
      final a = await open(_ownerA, remote: true);
      final requested = Completer<void>(), release = Completer<void>();
      respond = (r) async {
        requested.complete();
        await release.future;
        return _ok(1);
      };
      final one = expectLater(a.saveTemplate(_template), throwsStateError);
      final two = expectLater(a.preferences({'after': true}), throwsStateError);
      await requested.future;
      await login(_ownerB, 'synthetic-token-b');
      release.complete();
      await Future.wait([one, two]);
      expect(a.active, isFalse);
      expect(a.templates, isEmpty);
      expect(calls, hasLength(2));
      expect((await open(_ownerA)).templates, isEmpty);
      expect((await open(_ownerB)).templates, isEmpty);
    },
  );
}
