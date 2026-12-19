// Debug-only fixture. No Supabase initialization, provider, credentials or audio.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:noura/features/assistant/application/action_coordinator.dart';
import 'package:noura/features/assistant/application/food_action.dart';
import 'package:noura/features/assistant/data/food_preview_gateway.dart';
import 'package:noura/features/assistant/domain/assistant_action.dart';
import 'package:noura/features/food_logging/domain/food_diary.dart';
import 'package:noura/features/nutrition_diary/data/sqlite_nutrition_pending_store.dart';
import 'package:noura/features/nutrition_diary/domain/nutrition_food.dart';

const _a = 'fixture-a', _b = 'fixture-b';
const _key = '20000000-0000-4000-8000-000000000001';

void _require(bool condition) {
  if (!condition) throw StateError('Test condition failed');
}

Future<Map<String, dynamic>> _request(String event) async {
  final socket = await Socket.connect(
    InternetAddress.loopbackIPv4,
    38765,
    timeout: const Duration(seconds: 4),
  );
  try {
    socket.writeln(event);
    await socket.flush();
    final line = await socket
        .cast<List<int>>()
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .first
        .timeout(const Duration(seconds: 8));
    _require(line.length < 5000);
    return jsonDecode(line) as Map<String, dynamic>;
  } finally {
    socket.destroy();
  }
}

class _Loop implements FoodRecoveryGateway {
  int confirms = 0, lookups = 0;
  @override
  Future<FoodProof> preview(NutritionLogCommand c) async {
    final r = await _request('preview');
    _require(
      r['key'] == c.key &&
          r['food'] == c.foodId &&
          r['name'] == c.foodName &&
          r['day'] == c.date &&
          r['grams'] == c.grams.decimal &&
          r['meal'] == '2',
    );
    return FoodProof(
      c,
      FoodNutrition(Map<String, String>.from(r['nutrients'] as Map)),
      DateTime.parse(r['expires'] as String),
      nutritionId(r['challenge']),
      NutritionFoodSource(
        type: 'usda_fdc',
        reference: r['source'] as String,
        version: r['version'] as String,
        preparation: r['preparation'] as String,
        attribution: r['attribution'] as String,
      ),
    );
  }

  @override
  Future<NutritionLogReceipt> execute(FoodProof ticket) async {
    _require(ticket.command.key == _key && ++confirms == 1);
    return decodeFoodRecovery(
      ticket.command,
      await _request('confirm'),
      confirmation: true,
    ).receipt!;
  }

  @override
  Future<FoodRecovery> resolve(
    NutritionLogCommand command, {
    required bool closeExpired,
  }) async {
    _require(!closeExpired && command.key == _key && ++lookups == 1);
    return decodeFoodRecovery(command, await _request('lookup'));
  }

  @override
  Future<NutritionLogReceipt?> lookup(NutritionLogCommand command) async =>
      (await resolve(command, closeExpired: false)).receipt;
}

Future<String> _exercise() async {
  final store = SqliteNutritionPendingStore();
  final port = _Loop();
  var owner = _a;
  var refreshed = 0;
  final old = await store.load(_a);
  _require(await store.load(_b) == null);
  FoodActions service(String account) => FoodActions(
    owner: account,
    current: () => owner == account,
    store: store,
    gateway: port,
    now: DateTime.now,
    nextKey: () => _key,
    onReceipt: (_) => refreshed++,
  );
  final api = service(_a);
  if (old != null) {
    _require(old.assistant && old.key == _key);
    owner = _b;
    _require(await service(_b).recover(old) == FoodRecoveryStage.unknown);
    _require(
      await api.recover(old) == FoodRecoveryStage.unknown && port.lookups == 0,
    );
    _require(
      await store.load(_b) == null && (await store.load(_a))?.key == _key,
    );
    owner = _a;
    _require(await service(_a).recover(old) == FoodRecoveryStage.applied);
    _require(await store.load(_a) == null && refreshed == 1);
    _require(await service(_a).recover(old) == FoodRecoveryStage.unknown);
    _require(port.confirms == 0 && port.lookups == 1 && refreshed == 1);
    await _request('reconciled');
    return 'Đã đối soát · 1 biên nhận';
  }
  final meta = await _request('fixture');
  final food = NutritionFood(
    id: meta['food'] as String,
    kind: 'catalog',
    name: meta['name'] as String,
    estimated: false,
    source: NutritionFoodSource(
      type: 'usda_fdc',
      reference: 'fdc:169757',
      version: 'SR Legacy, April 2018',
      preparation: 'cooked, unenriched, without salt',
      attribution:
          'U.S. Department of Agriculture, Agricultural Research Service, FoodData Central',
    ),
    per100g: FoodNutrition({
      'kcal': '130',
      'protein': '2.69',
      'carb': '28.2',
      'fat': '0.28',
    }),
  );
  final actor = ActionCoordinator(
    () => owner == _a,
    (input) => api.prepare(input as FoodInput, food),
  );
  await actor.review(
    FoodInput(
      query: 'cơm',
      quantity: '150',
      day: meta['day'] as String,
      meal: 2,
      today: DateTime.now(),
    ),
  );
  _require(actor.stage == ActionStage.preview && await store.load(_a) == null);
  final ticket = actor.preview!;
  await Future.wait([
    for (var i = 0; i < 2; i++) actor.confirm(ticket, warningsAccepted: true),
  ]);
  _require(
    actor.stage == ActionStage.unknown && port.confirms == 1 && refreshed == 0,
  );
  _require((await store.load(_a))?.key == _key);
  owner = _b;
  _require(actor.stage == ActionStage.revoked && await store.load(_b) == null);
  await _request('durable');
  return 'Đang chờ đối soát';
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  var result = 'Kiểm tra thất bại';
  try {
    var debug = false;
    assert(() {
      debug = true;
      return true;
    }());
    _require(
      debug &&
          Platform.isAndroid &&
          const bool.fromEnvironment('NOURA_LOCAL_RECEIPT_TEST'),
    );
    result = await _exercise();
  } catch (_) {
    // Never display or persist a response or a proof.
  }
  runApp(
    MaterialApp(
      home: Scaffold(body: Center(child: Text('NOURA · Thử cục bộ\n$result'))),
    ),
  );
}
