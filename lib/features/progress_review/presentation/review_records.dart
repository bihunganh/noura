import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

import '../../auth/application/auth_controller.dart';
import '../../nutrition_diary/application/nutrition_add_controller.dart';
import '../../nutrition_diary/application/nutrition_diary_controller.dart';
import '../../nutrition_diary/domain/nutrition_food.dart';
import '../../nutrition_diary/application/meal_labels.dart';
import '../../nutrition_diary/domain/meal_names.dart';
import '../../workout/application/workout_host_providers.dart';
import '../../workout/domain/workout.dart';
import '../../workout/planner/binding.dart' show planBookProvider;
import '../../workout/planner/book.dart' show PlanBook;
import '../../workout/planner/calendar_engine.dart' show calendarLinks;
import '../application/review_app_host.dart';
import '../domain/progress_review.dart';
import 'review_display.dart';
import 'review_pages.dart';

/// Removing a record is separate from assistant writes. Closed unless the
/// host explicitly supplies a verified owner for this client and session.
final removalOwnerProvider = Provider<String?>((ref) => null);

const linkedWorkoutMessage =
    'Vào Lịch tập và chọn “Gỡ liên kết lịch sử” trước khi xóa buổi này.';

/// Both entry points refresh the signed-in owner's calendar before preview
/// and again before confirmation. The removal RPC is a separate transaction.
Future<String?> workoutCalendarRemovalProblem(
  PlanBook? book,
  String owner,
  String sessionId,
) async {
  const unavailable =
      'Chưa kiểm tra được liên kết. Hãy tải lại Lịch tập trước khi xóa.';
  if (book == null ||
      book.ownerId != owner ||
      !book.active ||
      !book.ready ||
      book.failed) {
    return unavailable;
  }
  try {
    await book.refresh();
    if (!book.active || !book.ready || book.failed || book.stale) {
      return unavailable;
    }
    return calendarLinks(book.calendar).contains(sessionId)
        ? linkedWorkoutMessage
        : null;
  } catch (_) {
    return unavailable;
  }
}

/// No labels, credentials or confirmation capability on disk.
class RemovalJournal {
  RemovalJournal(this.db);
  final Database db;
  static Future<void> schema(Database db, int v) => db.execute(
    'create table pending(owner text primary key, kind text not null, target text not null, request text not null, version integer not null)',
  );
  static Future<RemovalJournal> open() async => RemovalJournal(
    await openDatabase(
      '${await getDatabasesPath()}/review_removals_v1.db',
      version: 1,
      onCreate: schema,
    ),
  );
  Future<RemovalRef?> read(String owner) async {
    final rows = await db.query(
      'pending',
      where: 'owner=?',
      whereArgs: [owner],
    );
    if (rows.isEmpty) return null;
    final r = rows.single;
    return RemovalRef(
      r['kind'] as String,
      nutritionId(r['target']),
      nutritionId(r['request']),
      r['version'] as int,
    );
  }

  Future<void> keep(String owner, RemovalRef r) async {
    await db.insert('pending', {
      'owner': owner,
      'kind': r.kind,
      'target': r.id,
      'request': r.key,
      'version': r.version,
    }, conflictAlgorithm: ConflictAlgorithm.abort);
  }

  Future<bool> retire(String owner, RemovalRef r) => db
      .delete(
        'pending',
        where: 'owner=? and request=? and target=? and version=? and kind=?',
        whereArgs: [owner, r.key, r.id, r.version, r.kind],
      )
      .then((n) => n == 1);
}

class RemovalRef {
  const RemovalRef(this.kind, this.id, this.key, this.version);
  final String kind, id, key;
  final int version;
  bool matches(Map<String, dynamic> r) => r['key'] == key && r['kind'] == kind;
  bool terminal(Map<String, dynamic> r, {required bool lookup}) {
    if (!matches(r)) return false;
    if (r['status'] == 'closed') return true;
    return r['status'] == 'removed' &&
        r['session'] == id &&
        r['version'] == version &&
        r['replayed'] is bool &&
        (!lookup || r['replayed'] == true) &&
        r['at'] is String &&
        DateTime.tryParse(r['at'] as String)?.isUtc == true;
  }
}

class RemovalItem {
  const RemovalItem(
    this.kind,
    this.id,
    this.date,
    this.title, {
    this.sets,
    this.grams,
    this.meal,
    this.mealTitle,
  });
  final String kind, id, date, title;
  final int? sets, meal;
  final String? mealTitle;
  final double? grams;
  bool accepts(RemovalRef r, Map<String, dynamic> data) {
    if (!r.matches(data) ||
        data['status'] != 'preview' ||
        data['session'] != id ||
        data['date'] != date ||
        data['version'] is! int ||
        (data['version'] as int) < 1 ||
        data['title'] is! String ||
        data['expires'] is! String ||
        data['proof'] is! String) {
      return false;
    }
    final until = DateTime.tryParse(data['expires'] as String);
    if (until == null ||
        !until.isUtc ||
        !until.isAfter(DateTime.now().toUtc())) {
      return false;
    }
    if (kind == 'workout') return data['sets'] == sets;
    return kind == 'food' &&
        data['title'] == title &&
        data['grams'] == grams &&
        data['meal'] == meal;
  }

  String get label => kind == 'food'
      ? '${reviewDate(date)} · $title · ${reviewDecimal(grams!.toString())} g · ${mealTitle ?? storedMealName(meal, named: false)}'
      : '${reviewDate(date)} · $title · $sets hiệp';
}

// Review has its own history reader. Only an active M2 editor can
// veto based on its UI state. The persistent journal is always checked.
bool workoutRemovalReady({
  required bool queued,
  required bool active,
  required bool canNavigate,
  required bool dirty,
}) => !queued && !dirty && (!active || canNavigate);

final removalJournalProvider = Provider<Future<RemovalJournal> Function()>(
  (_) => RemovalJournal.open,
);

class ReviewRecords extends ConsumerStatefulWidget {
  const ReviewRecords({
    super.key,
    required ReviewAppHost this.host,
    required ReviewRequest this.request,
  }) : workout = null,
       isActive = null;
  const ReviewRecords.workout({
    super.key,
    required WorkoutSession this.workout,
    required bool Function() this.isActive,
  }) : host = null,
       request = null;
  final WorkoutSession? workout;
  final bool Function()? isActive;
  final ReviewAppHost? host;
  final ReviewRequest? request;
  @override
  ConsumerState<ReviewRecords> createState() => _RecordsState();
}

class _RecordsState extends ConsumerState<ReviewRecords> {
  bool busy = false, expanded = false;
  String? message;
  RemovalRef? pending, preview;
  RemovalItem? selected;
  String? proof;
  String? heading;
  DateTime? expires;
  bool get current {
    if (!mounted) return false;
    final target = widget.workout;
    if (target != null) {
      return target.status == WorkoutStatus.completed && widget.isActive!();
    }
    final host = widget.host!;
    return host.current &&
        identical(widget.request, host.controller.currentRequest);
  }

  String get owner => widget.workout?.ownerId ?? widget.host!.session.ownerId;

  @override
  void initState() {
    super.initState();
    final target = widget.workout;
    if (target == null) return;
    expanded = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (current) unawaited(choose(_workoutItem(target)));
    });
  }

  RemovalItem _workoutItem(WorkoutSession w) => RemovalItem(
    'workout',
    w.id,
    w.date.value,
    w.exercises.map((e) => e.displayName).join(', '),
    sets: w.exercises.fold<int>(0, (n, e) => n + e.sets.length),
  );
  void clearPreview() {
    preview = null;
    selected = null;
    proof = null;
    expires = null;
    heading = null;
  }

  Future<void> work(
    Future<void> Function(
      RemovalJournal,
      ({ProviderContainer container, bool Function() current, String owner}),
      Future<Map<String, dynamic>> Function(String, RemovalRef, String?),
    )
    task,
  ) async {
    if (busy || !current || ref.read(removalOwnerProvider) != owner) {
      return;
    }
    final container = ProviderScope.containerOf(context, listen: false);
    final account = owner;
    final client = ref.read(supabaseClientProvider);
    final session = client.auth.currentSession;
    if (session == null || session.user.id != owner) return;
    // The route can be popped after dispatch. Only the original, still
    // authenticated app scope may settle the receipt and refresh its data.
    bool sameSession() =>
        identical(client.auth.currentSession, session) &&
        identical(container.read(supabaseClientProvider), client) &&
        container.read(removalOwnerProvider) == account;
    bool valid() => current && sameSession();
    setState(() {
      busy = true;
      message = null;
    });
    Future<Map<String, dynamic>> send(
      String mode,
      RemovalRef r,
      String? token,
    ) async {
      if (!valid()) throw StateError('Session');
      final reply = await client
          .rpc(
            'm5_remove_record_v1',
            params: {
              'p_mode': mode,
              'p_kind': r.kind,
              'p_session': r.id,
              'p_key': r.key,
              'p_version': r.version,
              'p_proof': token,
            },
          )
          .retry(enabled: false)
          .timeout(const Duration(seconds: 12));
      final receipt = mode == 'confirm' || mode == 'lookup';
      if (!sameSession() ||
          (!receipt && !current) ||
          reply is! Map<String, dynamic>) {
        throw StateError('Result');
      }
      return reply;
    }

    try {
      final store = await ref.read(removalJournalProvider)();
      if (!valid()) return;
      pending = await store.read(owner);
      if (!valid()) return;
      await task(store, (
        container: container,
        current: sameSession,
        owner: account,
      ), send);
    } catch (_) {
      if (current) {
        clearPreview();
        message = pending != null
            ? 'Chưa rõ kết quả xóa. Hãy kiểm tra trạng thái, đừng gửi lại.'
            : 'Chưa thể kiểm tra. Hãy tải lại dữ liệu rồi thử lại.';
      }
    } finally {
      if (current) {
        setState(() {
          busy = false;
        });
      }
    }
  }

  Future<void> choose(RemovalItem item) => work((store, _, send) async {
    if (pending != null) return;
    final r = RemovalRef(item.kind, item.id, nutritionUuid(), 0);
    if (!await available(r)) return;
    final data = await send('preview', r, null);
    if (data['status'] == 'limited') {
      message = 'Chờ 60 giây trước khi xem lại.';
      return;
    }
    if (!item.accepts(r, data)) {
      message = 'Dữ liệu đã thay đổi hoặc không còn khả dụng. Hãy tải lại.';
      return;
    }
    proof = nutritionId(data['proof']);
    expires = DateTime.parse(data['expires'] as String);
    heading = data['title'] as String;
    preview = RemovalRef(item.kind, item.id, r.key, data['version'] as int);
    selected = item;
  });
  Future<bool> available(RemovalRef target) async {
    if (target.kind == 'food') {
      if (await ref.read(nutritionPendingStoreProvider).load(owner) != null) {
        message = 'Hãy kiểm tra yêu cầu đang chờ trong Nhật ký trước khi xóa.';
        return false;
      }
    } else {
      final problem = await workoutCalendarRemovalProblem(
        ref.read(planBookProvider),
        owner,
        target.id,
      );
      if (!current) return false;
      if (problem != null) {
        message = problem;
        return false;
      }
      final queued = await ref.read(workoutCommandStoreProvider).load(owner);
      if (!current) return false;
      final active = ref.exists(workoutHostControllerProvider);
      final workspace = active ? ref.read(workoutWorkspaceProvider) : null;
      if (!workoutRemovalReady(
        queued: queued != null,
        active: active,
        canNavigate: workspace?.state.canNavigate ?? false,
        dirty: workspace?.state.requiresDiscardConfirmation ?? false,
      )) {
        message = 'Tải lại Lịch sử tập và xử lý yêu cầu chờ trước khi xóa.';
        return false;
      }
    }
    return current;
  }

  Future<void> cancel() => work((store, _, send) async {
    final r = preview, token = proof;
    clearPreview();
    if (r == null || pending != null) return;
    await send('cancel', r, token);
    message = 'Đã hủy. Không gửi yêu cầu xóa.';
    if (mounted &&
        current &&
        widget.workout != null &&
        ModalRoute.of(context)?.isCurrent == true) {
      Navigator.pop(context, false);
    }
  });
  Future<void> finish(bool lookup) => work((store, scope, send) async {
    final r = lookup ? pending : preview;
    if (r == null) return;
    final token = proof;
    if (!lookup) {
      if (pending != null ||
          token == null ||
          expires == null ||
          !expires!.isAfter(DateTime.now().toUtc())) {
        clearPreview();
        message = 'Bản xem trước hết hiệu lực.';
        return;
      }
      if (!await available(r)) return;
      clearPreview();
      await store.keep(scope.owner, r);
      pending = r;
    }
    final data = await send(
      lookup ? 'lookup' : 'confirm',
      r,
      lookup ? null : token,
    );
    if (!r.terminal(data, lookup: lookup)) {
      message = 'Chưa rõ kết quả xóa. Hãy kiểm tra trạng thái, đừng gửi lại.';
      return;
    }
    if (!scope.current() ||
        !await store.retire(scope.owner, r) ||
        !scope.current()) {
      return;
    }
    final removed = data['status'] == 'removed';
    if (removed) {
      final app = scope.container;
      if (r.kind == 'food') {
        unawaited(app.read(nutritionDiaryControllerProvider.notifier).reload());
      } else {
        final w = app.exists(workoutHostControllerProvider)
            ? app.read(workoutWorkspaceProvider)
            : null;
        if (w != null) unawaited(w.refreshHistory());
      }
    }
    if (!current || !mounted) return;
    pending = null;
    final note = removed
        ? 'Đã xác nhận xóa thành công.'
        : 'Yêu cầu đã kết thúc. Dữ liệu không thay đổi.';
    message = note;
    if (ModalRoute.of(context)?.isCurrent == true) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(note)));
    }
    if (widget.workout != null) {
      if (ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context, removed);
      }
    } else if (removed) {
      await widget.host!.select(widget.request!.selection);
    }
  });
  @override
  Widget build(BuildContext context) {
    final permitted = ref.watch(removalOwnerProvider);
    if (!current || permitted != owner) {
      if (widget.workout != null) {
        return TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Phiên đã thay đổi. Đóng'),
        );
      }

      return const SizedBox.shrink();
    }
    final options = <RemovalItem>[];
    if (widget.workout == null) {
      try {
        final rows = widget.host!.controller.exportRows(widget.request!);
        final labels =
            ref.watch(mealLabelsProvider(rows.meals)).asData?.value ??
            const <String>{};
        for (final f in rows.meals) {
          if (f.ownerId != owner) return const SizedBox.shrink();
          options.add(
            RemovalItem(
              'food',
              f.id,
              f.date,
              f.foodName,
              grams: double.parse(f.grams.decimal),
              meal: f.slot,
              mealTitle: f.title(labels),
            ),
          );
        }
        for (final w in rows.sessions) {
          if (w.ownerId != owner) return const SizedBox.shrink();
          if (w.status == WorkoutStatus.completed) {
            options.add(_workoutItem(w));
          }
        }
      } catch (_) {
        return const SizedBox.shrink();
      }
    }
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.workout == null)
          TextButton.icon(
            icon: Icon(expanded ? Icons.expand_less : Icons.manage_search),
            label: Text(expanded ? 'Đóng quản lý' : 'Quản lý bản ghi'),
            onPressed: busy || preview != null
                ? null
                : () {
                    setState(() {
                      expanded = !expanded;
                    });
                    if (expanded) unawaited(work((_, _, _) async {}));
                  },
          ),
        if (expanded) ...[
          if (busy) const LinearProgressIndicator(),
          if (message != null) Text(message!),
          if (pending != null) ...[
            const Text('Đang có yêu cầu xóa cần kiểm tra.'),
            OutlinedButton(
              onPressed: busy ? null : () => finish(true),
              child: const Text('Kiểm tra trạng thái xóa'),
            ),
          ] else if (preview != null) ...[
            Text(
              'Kiểm tra trước khi xóa',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text(selected!.label),
            if (selected!.kind == 'workout' && heading!.isNotEmpty)
              Text(heading!),
            Text(
              'Không thể hoàn tác. NOURA vẫn giữ lịch sử xác nhận xóa (bản ${preview!.version}).',
            ),
            OutlinedButton(
              onPressed: busy ? null : cancel,
              child: const Text('Hủy xóa'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
              ),
              onPressed: busy ? null : () => finish(false),
              child: const Text('Xác nhận xóa'),
            ),
          ] else if (widget.workout == null) ...[
            if (options.isEmpty)
              const Text('Chưa có món hoặc buổi tập đã hoàn tất.'),
            ReviewPages(
              items: options,
              buildPage: (rows) => Column(
                children: [
                  for (final item in rows)
                    ListTile(
                      title: Text(item.label),
                      subtitle: const Text('Xem trước khi xóa'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: busy ? null : () => choose(item),
                    ),
                ],
              ),
            ),
          ],
        ],
        if (widget.workout != null && preview == null)
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context, false),
            child: const Text('Đóng'),
          ),
      ],
    );
    if (widget.workout == null) return content;
    return PopScope(canPop: !busy, child: content);
  }
}
