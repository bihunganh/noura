import 'dart:async';
import 'dart:convert';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sqflite/sqflite.dart';
import 'package:crypto/crypto.dart';
import '../domain/workout.dart';
import '../application/workout_catalog_option.dart';
import '../data/supabase_workout_read_gateway.dart';
import 'calendar.dart' show calendarDays, linkSlot;
import 'calendar_engine.dart'
    show calendarDayLabel, calendarTime, calendarUsesTemplate;
import 'reminder_policy.dart';

class PlanMove {
  const PlanMove({
    required this.exerciseId,
    required this.basisId,
    required this.side,
    required this.name,
    this.sets = 3,
    this.warmups = 0,
    this.low = 8,
    this.high = 12,
    this.rest = 90,
    this.load = '',
    this.note = '',
    this.group = '',
    this.drop = false,
  });
  final String exerciseId, basisId, name, load, note, group;
  final WorkoutSide side;
  final bool drop;
  final int sets, warmups, low, high, rest;
  Map<String, dynamic> toJson() => {
    'id': exerciseId,
    'basis': basisId,
    'side': side.name,
    'name': name,
    'load': load,
    'note': note,
    'group': group,
    'drop': drop,
    'sets': sets,
    'warmups': warmups,
    'low': low,
    'high': high,
    'rest': rest,
  };
  factory PlanMove.fromJson(Map<String, dynamic> j) => PlanMove(
    exerciseId: j['id'],
    basisId: j['basis'],
    side: WorkoutSide.values.byName(j['side']),
    name: j['name'],
    load: j['load'],
    note: j['note'],
    group: j['group'],
    drop: j['drop'],
    sets: j['sets'],
    warmups: j['warmups'],
    low: j['low'],
    high: j['high'],
    rest: j['rest'],
  );
}

sealed class PlanEntry {
  String get id;
  String get name;
}

class PlanTemplate implements PlanEntry {
  const PlanTemplate({
    required this.id,
    required this.name,
    required this.moves,
  });
  @override
  final String id, name;
  final List<PlanMove> moves;
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'moves': moves.map((m) => m.toJson()).toList(),
  };
  factory PlanTemplate.fromJson(Map<String, dynamic> j) => PlanTemplate(
    id: j['id'],
    name: j['name'],
    moves: [for (final e in j['moves']) PlanMove.fromJson(e)],
  );
}

class PlanProgram implements PlanEntry {
  const PlanProgram({required this.id, required this.name, required this.days});
  @override
  final String id, name;
  final List<String?> days;
  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'days': days};
  factory PlanProgram.fromJson(Map<String, dynamic> j) => PlanProgram(
    id: j['id'],
    name: j['name'],
    days: List<String?>.from(j['days']),
  );
}

class BookScope extends InheritedWidget {
  const BookScope({required this.book, required super.child, super.key});
  final PlanBook book;
  @override
  bool updateShouldNotify(BookScope oldWidget) => book != oldWidget.book;
}

class PlanBook extends ChangeNotifier {
  PlanBook(
    this.ownerId, {
    this.catalog = const [],
    this.valid,
    this.database,
    this.client,
    this.clock,
  });
  static PlanBook? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<BookScope>()?.book;
  final String ownerId;
  final bool Function()? valid;
  final Database? database;
  final SupabaseClient? client;
  int _revision = 0;
  bool stale = false;
  void revoke() {
    _closed = true;
    scheduleMicrotask(() {
      if (!_disposed) notifyListeners();
    });
  }

  bool _disposed = false;
  void _validate(Map<String, dynamic> d) {
    if (d['calendar'] is! Map<String, dynamic> ||
        d['settings'] is! Map<String, dynamic> ||
        d['templates'] is! List ||
        d['programs'] is! List) {
      throw const FormatException();
    }
    for (final j in d['templates']) {
      final t = PlanTemplate.fromJson(j);
      if (t.moves.length > 50 ||
          t.moves.any(
            (m) =>
                m.sets < 1 || m.sets > 100 || m.warmups < 0 || m.warmups > 100,
          )) {
        throw const FormatException();
      }
    }
    for (final j in d['programs']) {
      if (PlanProgram.fromJson(j).days.length != 7) {
        throw const FormatException();
      }
    }
    calendarDays(d['calendar'], today, today.add(const Duration(days: 90)));
  }

  Future<void> refresh() => _queue(() async {
    if (client == null) return;
    try {
      final row = await client!
          .from('m6_training_plans')
          .select('owner_id,revision,payload')
          .eq('owner_id', ownerId)
          .maybeSingle()
          .timeout(const Duration(seconds: 12));
      if (!active) return;
      if (row != null) {
        if (row['owner_id'] != ownerId ||
            row['revision'] is! int ||
            row['revision'] <= 0 ||
            row['revision'] < _revision) {
          throw StateError('Phiên không khớp');
        }
        if (row['revision'] != _revision || stale) {
          final d = row['payload'] as Map<String, dynamic>;
          _validate(d);
          await _store('book', jsonEncode({...d, 'revision': row['revision']}));
          _restore(d);
          _revision = row['revision'];
        }
      } else if (_revision > 0) {
        throw StateError('Chưa đọc được lịch');
      }
      stale = false;
      notifyListeners();
      await reminders();
    } catch (_) {
      if (active) {
        stale = true;
        notifyListeners();
      }
    }
  });
  final DateTime? clock;
  bool _closed = false;
  bool get active => !_closed && (valid?.call() ?? true);
  List<WorkoutCatalogOption> catalog;
  List<WorkoutSession> previous = const [];
  PlanTemplate? currentTemplate;
  DateTime get today => DateUtils.dateOnly(clock ?? DateTime.now());
  String newId() => newWorkoutUuid();
  static const _channel = MethodChannel('noura/m6/training');
  String get scope => sha256.convert(utf8.encode(ownerId)).toString();
  List<PlanTemplate> templates = const [];
  List<PlanProgram> programs = const [];
  Map<String, dynamic> calendar = {};
  Map<String, dynamic> settings = {};
  final _extras = <String, Map<String, dynamic>>{};
  Map<String, dynamic> live(String sessionId) =>
      _extras.putIfAbsent(sessionId, () => {});
  Map<String, dynamic> metadata(String sessionId) =>
      _extras[sessionId] ?? const {};
  Future<void> _tail = Future.value();
  bool ready = false;
  bool failed = false;
  String? warning;
  static Future<Database> openDatabaseForPlans() async => openDatabase(
    'noura_training_v1.db',
    version: 1,
    onCreate: (db, _) => db.execute(
      'CREATE TABLE plans (owner TEXT NOT NULL, item TEXT NOT NULL, payload TEXT NOT NULL, PRIMARY KEY(owner,item))',
    ),
  );
  Future<Database> _db() async => database ?? await openDatabaseForPlans();
  Future<void> load() async {
    try {
      final db = await _db();
      final rows = await db.query(
        'plans',
        where: 'owner=?',
        whereArgs: [ownerId],
      );
      if (!active) return;
      for (final row in rows) {
        final key = row['item'] as String;
        final data =
            jsonDecode(row['payload'] as String) as Map<String, dynamic>;
        if (key == 'book') {
          _revision = data['revision'] ?? 0;
          _restore(data);
        } else if (key.startsWith('live/')) {
          _extras[key.substring(5)] = data;
        }
      }
      ready = true;
      failed = false;
      notifyListeners();
      await reminders();
      if (active && client != null) await refresh();
    } catch (_) {
      if (active) {
        failed = true;
        notifyListeners();
      }
    }
  }

  void _restore(Map<String, dynamic> d) {
    final ts = [for (final j in d['templates']) PlanTemplate.fromJson(j)];
    final ps = [for (final j in d['programs']) PlanProgram.fromJson(j)];
    calendar = d['calendar'];
    settings = d['settings'];
    templates = ts;
    programs = ps;
    if (currentTemplate != null &&
        !ts.any((t) => t.id == currentTemplate!.id)) {
      currentTemplate = null;
    }
  }

  Map<String, dynamic> snapshot() => {
    'templates': templates.map((e) => e.toJson()).toList(),
    'programs': programs.map((e) => e.toJson()).toList(),
    'calendar': calendar,
    'settings': settings,
  };
  Future<void> _queue(Future<void> Function() work) {
    final next = _tail.then((_) {
      if (!active || !ready) throw StateError('Phiên đã đổi');
      return work();
    });
    _tail = next.catchError((Object _) {});
    return next;
  }

  Future<void> _store(String key, String payload) async {
    final db = await _db();
    if (!active) throw StateError('Phiên đã đổi');
    await db.insert('plans', {
      'owner': ownerId,
      'item': key,
      'payload': payload,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    if (!active) throw StateError('Phiên đã đổi');
  }

  Future<void> saveLive(String sessionId) =>
      _queue(() => _store('live/$sessionId', jsonEncode(live(sessionId))));
  Future<void> _edit(void Function(Map<String, dynamic>) modify) =>
      _queue(() async {
        final data = jsonDecode(jsonEncode(snapshot())) as Map<String, dynamic>;
        modify(data);
        if (stale) throw StateError('Hãy tải lại lịch');
        _validate(data);
        final payload = jsonEncode(data);
        var nextRevision = _revision;
        if (client != null) {
          try {
            final result = await client!
                .rpc(
                  'save_m6_training_plan',
                  params: {
                    'p_owner': ownerId,
                    'p_revision': _revision,
                    'p_payload': data,
                  },
                )
                .timeout(const Duration(seconds: 14));
            if (!active || result != _revision + 1) {
              throw StateError('Chưa xác minh lưu');
            }
            nextRevision = result as int;
          } catch (_) {
            if (active) {
              stale = true;
              notifyListeners();
            }
            rethrow;
          }
        }
        try {
          await _store('book', jsonEncode({...data, 'revision': nextRevision}));
        } catch (_) {
          if (active) {
            stale = true;
            notifyListeners();
          }
          rethrow;
        }
        _revision = nextRevision;
        _restore(jsonDecode(payload));
        stale = false;
        notifyListeners();
        await reminders();
      });
  Future<void> saveCalendar(Map<String, dynamic> value) {
    final available = templates;
    return _edit((d) {
      if (!identical(available, templates)) {
        final ids = templates.map((t) => t.id).toSet();
        if (available.any(
          (t) => !ids.contains(t.id) && calendarUsesTemplate(value, t.id),
        )) {
          throw StateError('Mẫu buổi tập đã thay đổi');
        }
      }
      d['calendar'] = value;
    });
  }

  String? deletionProblem(PlanEntry item) {
    final Iterable<PlanEntry> entries = item is PlanProgram
        ? programs
        : templates;
    final matches = entries.where((e) => e.id == item.id);
    if (!active ||
        !ready ||
        failed ||
        stale ||
        item.id.isEmpty ||
        matches.length != 1 ||
        !identical(matches.single, item)) {
      return 'Dữ liệu chưa sẵn sàng hoặc đã thay đổi. Hãy tải lại giáo án.';
    }
    if (item is PlanTemplate) {
      for (final p in programs) {
        if (p.days.contains(item.id)) {
          return 'Hãy đổi mẫu trong chương trình “${p.name}” trước khi xóa mẫu này.';
        }
      }
      if (calendarUsesTemplate(calendar, item.id)) {
        return 'Lịch tập vẫn dùng mẫu này. Hãy kiểm tra các buổi liên quan trong Lịch tập trước khi xóa.';
      }
    }
    return null;
  }

  Future<void> deleteEntry(PlanEntry item) => _edit((d) {
    // Check again inside the write queue, after any pending edits.
    final problem = deletionProblem(item);
    if (problem != null) throw StateError(problem);
    final key = item is PlanProgram ? 'programs' : 'templates';
    (d[key] as List).removeWhere((e) => e['id'] == item.id);
  });
  Future<void> preferences(Map<String, dynamic> value) => _edit(
    (d) => d['settings'] = <String, dynamic>{...d['settings'], ...value},
  );
  Future<void> saveTemplate(PlanTemplate t) => _upsert([t], null);
  Future<void> saveProgram(PlanProgram p) => _upsert([], p);
  Future<void> savePreset(List<PlanTemplate> ts, PlanProgram p) =>
      _upsert(ts, p);
  Future<void> _upsert(List<PlanTemplate> ts, PlanProgram? p) => _edit((d) {
    void update(String key, Map<String, dynamic> record) {
      final list = d[key] as List;
      final index = list.indexWhere((e) => e['id'] == record['id']);
      if (index < 0) {
        list.add(record);
      } else {
        list[index] = record;
      }
    }

    for (final t in ts) {
      update('templates', t.toJson());
    }
    if (p != null) {
      if (p.days.length != 7 ||
          p.days.whereType<String>().any(
            (id) => !(d['templates'] as List).any((e) => e['id'] == id),
          )) {
        throw ArgumentError('Lịch tuần không hợp lệ');
      }
      update('programs', p.toJson());
    }
  });
  Future<void> complete(String id) => _edit((d) {
    final slot = metadata(id)['slot'];
    if (slot is String) {
      d['calendar'] = linkSlot(d['calendar'], slot, id);
    }
  });
  static Future<void> signOut() async {
    try {
      await _channel.invokeMethod('clear');
    } catch (_) {}
  }

  Future<bool> request() async {
    if (!active) return false;
    try {
      return await _channel.invokeMethod<bool>('request') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> restAlarm(DateTime? end) async {
    if (!active) return;
    try {
      await _channel.invokeMethod('rest', {
        'scope': scope,
        'time': end?.millisecondsSinceEpoch ?? 0,
      });
    } catch (_) {}
  }

  Future<void> reminders() async {
    if (!active || database != null) return;
    final now = DateTime.now();
    final events = <Map<String, dynamic>>[];
    final recentKeys = <String>[];
    final ownerScope = scope;
    final cutoff = now.subtract(const Duration(days: 1));
    void add(DateTime time, String type, String slotId) {
      if (time.isBefore(cutoff) || trainingQuiet(time, settings)) return;
      final stamp = time.millisecondsSinceEpoch;
      final key = sha256
          .convert(utf8.encode(jsonEncode([ownerScope, slotId, type, stamp])))
          .toString();
      // A delivered event is no longer in the future queue. Revalidate its
      // action and pending snooze against the current calendar on every sync.
      if (!time.isAfter(now)) {
        recentKeys.add(key);
        return;
      }
      events.add({'time': stamp, 'type': type, 'key': key});
    }

    if (settings['enabled'] != false) {
      for (final slot in calendarDays(
        calendar,
        today.subtract(const Duration(days: 1)),
        today.add(const Duration(days: 90)),
      )) {
        for (final (time, type) in trainingTimes(slot, settings)) {
          add(time, type, slot.id);
        }
      }
      if (settings['weekly'] == true) {
        for (int d = -1; d < 90; d++) {
          final day = DateTime(today.year, today.month, today.day + d, 20);
          if (day.weekday == 7) {
            add(day, 'weekly', 'weekly');
          }
        }
      }
    }
    events.sort((a, b) => (a['time'] as int).compareTo(b['time']));
    if (!active) return;
    // Keep the same upper bound as TrainingReminder.schedule on Android.
    const limit = 256;
    final queued = events.take(limit).toList();
    try {
      final result = await _channel.invokeMethod<bool>('schedule', {
        'scope': scope,
        'events': queued,
        'recentKeys': recentKeys,
        'quietStart': settings['quietStart'] ?? 22,
        'quietEnd': settings['quietEnd'] ?? 7,
      });
      if (active) {
        if (result != true && events.isNotEmpty) {
          warning = 'Thông báo đang tắt. Bật nhắc tập để nhận trên máy này.';
        } else if (events.length > limit) {
          final last = DateTime.fromMillisecondsSinceEpoch(
            queued.last['time'] as int,
          );
          final time = calendarTime(last.hour * 60 + last.minute);
          warning =
              'Máy chỉ đặt trước được $limit mốc nhắc. '
              'Mở lại NOURA trước $time ngày ${calendarDayLabel(last)} '
              'để đặt các mốc tiếp theo.';
        } else {
          warning = null;
        }
        notifyListeners();
      }
    } catch (_) {
      if (active && events.isNotEmpty) {
        warning = 'Chưa đặt được nhắc tập trên máy này.';
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _closed = true;
    _disposed = true;
    super.dispose();
  }
}
