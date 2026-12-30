import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/config/progress_candidate_qa_targets.dart';
import '../features/auth/application/auth_controller.dart';
import '../features/progress/application/progress_host_providers.dart';
import '../features/progress/application/progress_runtime_policy.dart';
import '../features/progress/application/progress_submission_providers.dart';
import '../features/progress/application/progress_review_projection.dart';
import '../features/progress/data/progress_candidate_faults.dart';
import 'progress_candidate_qa_fixture.dart';
import 'progress_candidate_qa_probes.dart';
import 'progress_candidate_qa_scenarios.dart';

/// Root-shell lifetime only. No SDK call, SQLite or credentials on construction.
class ProgressExtendedQaSession extends ChangeNotifier {
  final attempted = <String>{};
  final reports = <String>[];
  bool busy = false, halted = false, controlVerified = false, _disposed = false;
  ProgressCandidateStaleSessionProbe? stale;
  ProgressCandidateStaleSessionProbe? staleDirect;
  ProgressCandidateQaScenarios? scenario;
  ProgressReviewProjection? projection;
  String? get projectionJson => projection?.isCurrent == true
      ? const JsonEncoder.withIndent('  ').convert(projection!.read())
      : null;
  Future<void> invoke(
    String key,
    Future<void> Function() action, {
    bool repeatable = false,
  }) async {
    if (_disposed ||
        halted ||
        busy ||
        (!repeatable && attempted.contains(key))) {
      return;
    }
    busy = true;
    if (!repeatable) attempted.add(key);
    notifyListeners();
    try {
      await action();
    } catch (_) {
      report('$key: local_or_scope_or_unknown; no backend PASS');
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  void report(String value) {
    if (_disposed) return;
    reports.add(value);
    notifyListeners();
  }

  void outcome(
    String key,
    ProgressQaProbeOutcome value,
    int? status,
    String? code,
  ) {
    if (value == ProgressQaProbeOutcome.unexpectedAllowed) halted = true;
    report('$key: ${value.name}; HTTP $status; code ${code ?? "none"}');
  }

  @override
  void dispose() {
    _disposed = true;
    stale?.close();
    staleDirect?.close();
    unawaited(scenario?.close());
    super.dispose();
  }
}

class ProgressCandidateExtendedQaPanel extends ConsumerStatefulWidget {
  const ProgressCandidateExtendedQaPanel({
    required this.session,
    required this.actor,
    super.key,
  });
  final ProgressExtendedQaSession session;
  final String actor;
  @override
  ConsumerState<ProgressCandidateExtendedQaPanel> createState() =>
      _ExtendedState();
}

class _ExtendedState extends ConsumerState<ProgressCandidateExtendedQaPanel> {
  bool confirming = false;
  ProgressExtendedQaSession get s => widget.session;
  Future<void> perform(
    String key,
    String description,
    Future<void> Function() action, {
    bool repeatable = false,
  }) async {
    if (confirming ||
        s.busy ||
        s.halted ||
        (!repeatable && s.attempted.contains(key))) {
      return;
    }
    setState(() => confirming = true);
    final actorBefore = widget.actor;
    final scopeBefore = ref.read(progressSdkSessionSourceProvider)?.scope;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xác nhận QA C9'),
        content: Text(description),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Xác nhận'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    setState(() => confirming = false);
    if (yes == true &&
        widget.actor == actorBefore &&
        identical(
          ref.read(progressSdkSessionSourceProvider)?.scope,
          scopeBefore,
        ) &&
        (scopeBefore?.isCurrent() ??
            (ref.read(supabaseClientProvider).auth.currentSession == null))) {
      await s.invoke(key, action, repeatable: repeatable);
    }
  }

  ProgressCandidateQaProbe probe() => ProgressCandidateQaProbe.fromCandidate(
    config: ref.read(progressRuntimeConfigProvider)!,
    client: ref.read(supabaseClientProvider),
    source: ref.read(progressSdkSessionSourceProvider)!,
    policy: ref.read(progressRuntimePolicyProvider),
    anonymous: widget.actor == 'anon',
  );
  Future<void> runProbe(ProgressQaNegativeProbe kind) async {
    const owner = String.fromEnvironment('NOURA_PROGRESS_CANDIDATE_OWNER_A');
    final p = probe();
    final bytes = progressQaFixtureJpeg();
    final key = '${widget.actor}:${kind.name}:04';
    try {
      final value = await p.run(
        probe: kind,
        ownerId: owner,
        photoId: progressQaNegativePhoto,
        destinationId: kind == ProgressQaNegativeProbe.copy
            ? progressQaCopyDestination
            : progressQaMoveDestination,
        jpeg: bytes,
        expectedSha256: progressQaFixtureSha256,
        actorBinding: switch (widget.actor) {
          'A' => ProgressQaActorBinding.owner,
          'B' => ProgressQaActorBinding.foreign,
          _ => ProgressQaActorBinding.anonymous,
        },
      );
      if (kind == ProgressQaNegativeProbe.ownerRead) {
        s.controlVerified = value == ProgressQaProbeOutcome.verifiedOwnerRead;
      }
      // Unknown mutating results require independent read-only postflight before continuation.
      if ({
            ProgressQaNegativeProbe.upsert,
            ProgressQaNegativeProbe.copy,
            ProgressQaNegativeProbe.move,
          }.contains(kind) &&
          value == ProgressQaProbeOutcome.unresolved) {
        s.halted = true;
      }
      s.outcome(key, value, p.httpStatus, p.semanticCode);
      s.report('probe_stage: $key; ${p.transportStage.name}; ${p.failureKind}');
    } finally {
      bytes.fillRange(0, bytes.length, 0);
      p.close();
    }
  }

  Future<ProgressCandidateQaScenarios> scenarios() async {
    final old = s.scenario;
    if (old != null && old.current) return old;
    await old?.close();
    if (!mounted) throw StateError('QA panel closed');
    final gateway = ref.read(progressMutationGatewayProvider);
    if (gateway == null) throw StateError('Calendar unavailable');
    final next = ProgressCandidateQaScenarios.fromCandidate(
      config: ref.read(progressRuntimeConfigProvider)!,
      client: ref.read(supabaseClientProvider),
      source: ref.read(progressSdkSessionSourceProvider)!,
      policy: ref.read(progressRuntimePolicyProvider),
      calendarFor: gateway.context,
    );
    s.scenario = next;
    return next;
  }

  Future<void> scenario(String key) async {
    final q = await scenarios();
    final before = q.reports.length;
    switch (key) {
      case 'seed04':
        await q.seedNegative(true);
      case 'reconcile04':
        await q.reconcileSeed(true);
      case 'inspect':
        await q.inspectFixtures(true);
      case 'seedQuota01':
        await q.seedQuota(true);
      case 'parallelQuota01':
        await q.raceQuota(true);
      case 'cleanupQuota01':
        await q.cleanupQuota(true);
      case 'startRace03':
        await q.startRace(true);
      case 'deleteRace03':
        await q.deleteRace(true);
      case 'releaseRace03':
        await q.releaseRace(true);
      case 'boundedRace23':
        await q.boundedRace(true);
    }
    for (final row in q.reports.skip(before)) {
      if (row.contains(': unknown_or_blocked;')) s.halted = true;
      s.report(row);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!progressCandidateExtendedQaEnabled) return const SizedBox.shrink();
    final policy = ref.watch(progressRuntimePolicyProvider);
    final source = ref.watch(progressSdkSessionSourceProvider);
    final faults = policy.requestBudget?.qaFaults;
    return ListenableBuilder(
      listenable: Listenable.merge([s, ?faults]),
      builder: (context, _) {
        final actor = widget.actor;
        Widget button(
          String key,
          String label,
          String detail,
          Future<void> Function() action, {
          bool enabled = true,
          bool repeatable = false,
        }) => OutlinedButton(
          onPressed:
              !confirming &&
                  !s.busy &&
                  !s.halted &&
                  enabled &&
                  (repeatable || !s.attempted.contains(key))
              ? () => perform(key, detail, action, repeatable: repeatable)
              : null,
          child: Text(label),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Divider(),
            const Text('C11 · SDK cố định; chưa tự tính PASS'),
            button(
              'reviewProjection',
              'Đối chiếu dữ liệu Review M3',
              'Chụp lease dữ liệu đã lưu theo đúng phiên/khoảng/giai đoạn hiện tại. Không gửi HTTP hoặc ghi dữ liệu; lease đổi phải chụp lại.',
              () async {
                s.projection = ProgressReviewProjection.capture(
                  controller: ref.read(progressControllerProvider),
                  currentScope: () => source?.scope,
                );
                s.report('Review: captured current saved projection; no I/O');
              },
              enabled: source?.scope?.isCurrent() == true,
              repeatable: true,
            ),
            if (s.projectionJson case final String projection)
              SelectableText(projection),
            const Text(
              '22/11: ảnh tổng hợp mới. 21/11: tối đa ba chỗ giữ ảnh, chưa upload. 23/11: upload/xóa có thể để lại pending cách ly. Không ghi ảnh 29/11 hoặc 07/12.',
            ),
            if (s.halted)
              const Text(
                'ĐÃ DỪNG: kết quả bất thường/chưa rõ. Chỉ đối soát đọc ngoài app và đóng cổng; không dọn tự động.',
              ),
            if (actor == 'A') ...[
              for (final item in <(String, String, String)>[
                (
                  'seed04',
                  'Tạo ảnh tổng hợp 22/11',
                  'Ghi ảnh $progressQaNegativePhoto qua journal bền vững; không tự gửi lại khi chưa rõ.',
                ),
                (
                  'reconcile04',
                  'Đối soát lệnh ảnh 22/11 cũ',
                  'Chỉ đối soát đúng ID/lệnh chờ, không upload lại.',
                ),
                (
                  'inspect',
                  'Đọc trạng thái các ID QA',
                  'Gọi inspect trên các ID đã biên dịch; null không chứng minh Storage trống.',
                ),
                (
                  'seedQuota01',
                  'Giữ hai suất 21/11',
                  'Reserve hai ID cố định 21/11; không begin/upload. Cần đối soát trước tranh suất.',
                ),
                (
                  'parallelQuota01',
                  'Hai SDK cùng tranh suất cuối 21/11',
                  'Hai SDK reserve đồng thời hai ID cố định; cần chứng cứ server đúng ba hàng.',
                ),
                (
                  'cleanupQuota01',
                  'Thu hồi suất chưa từng upload 21/11',
                  'Chỉ reserved v1 chưa dispatch, cùng delete command; không xóa writer chưa rõ.',
                ),
                (
                  'boundedRace23',
                  'Kiểm tranh chấp tải lên và xóa 23/11',
                  'Một xác nhận: reserve/begin đúng ảnh $progressQaRacePhoto, giữ stream SDK thật, gửi CAS xóa ngay trong thời gian giữ rồi thả writer gốc/inspect. Kết quả xóa chưa rõ sẽ không thả để tiếp tục upload; không gửi lại và không ép settled.',
                ),
                (
                  'startRace03',
                  'Bắt đầu upload giữ thân 23/11',
                  'Reserve/begin ảnh $progressQaRacePhoto, giữ thân tối đa 12 giây; không thử lại writer.',
                ),
                (
                  'deleteRace03',
                  'Xóa 23/11 khi writer đang giữ',
                  'CAS v2 cùng command $progressQaRaceDeleteCommand; cần làm ngay khi writer còn giữ.',
                ),
                (
                  'releaseRace03',
                  'Thả writer gốc và đối soát 23/11',
                  'Không upload lại. Writer chưa xác định phải giữ pending và suất cách ly.',
                ),
              ])
                button(
                  item.$1,
                  item.$2,
                  item.$3,
                  () => scenario(item.$1),
                  repeatable: {
                    'inspect',
                    'reconcile04',
                    'cleanupQuota01',
                  }.contains(item.$1),
                ),
            ],
            button(
              'A:ownerRead:04',
              'Đọc đối chứng A ảnh 22/11 + SHA',
              'GET ảnh $progressQaNegativePhoto và kiểm SHA cố định; không hiển thị ảnh.',
              () => runProbe(ProgressQaNegativeProbe.ownerRead),
              enabled: actor == 'A',
            ),
            if (actor == 'B' || actor == 'anon')
              button(
                '$actor:read:04',
                '$actor · SDK GET ảnh 22/11',
                'Một GET vào cùng ảnh đối chứng 22/11. Không tự tính mã 400/404 là chứng cứ cách ly.',
                () => runProbe(
                  actor == 'B'
                      ? ProgressQaNegativeProbe.foreignRead
                      : ProgressQaNegativeProbe.anonymousRead,
                ),
                enabled: s.controlVerified,
              ),
            for (final kind in [
              ProgressQaNegativeProbe.canonicalRead,
              ProgressQaNegativeProbe.sign,
              ProgressQaNegativeProbe.upsert,
              ProgressQaNegativeProbe.copy,
              ProgressQaNegativeProbe.move,
              ProgressQaNegativeProbe.list,
            ])
              button(
                '$actor:${kind.name}:04',
                '$actor · SDK ${kind.name} ảnh 22/11',
                '$actor gửi đúng một SDK ${kind.name} trên $progressQaNegativePhoto; copy/move chỉ tới ID QA cố định. Nếu backend cho phép bất ngờ thì dừng, không dùng URL hoặc dọn tự động.',
                () => runProbe(kind),
                enabled:
                    {'A', 'B', 'anon'}.contains(actor) &&
                    (kind == ProgressQaNegativeProbe.canonicalRead ||
                        s.controlVerified),
              ),
            button(
              'captureStale',
              'Giữ phiên A trong RAM để thử sau đăng xuất',
              'Không gửi HTTP. Giữ nội bộ tối đa hai phút; tự đăng xuất A bình thường rồi quay lại QA khi anon.',
              () async {
                s.stale?.close();
                s.stale =
                    ProgressCandidateStaleSessionProbe.captureFromCandidate(
                      config: ref.read(progressRuntimeConfigProvider)!,
                      client: ref.read(supabaseClientProvider),
                      source: source!,
                      policy: policy,
                    );
                s.staleDirect?.close();
                s.staleDirect =
                    ProgressCandidateStaleSessionProbe.captureFromCandidate(
                      config: ref.read(progressRuntimeConfigProvider)!,
                      client: ref.read(supabaseClientProvider),
                      source: source,
                      policy: policy,
                      canonical: true,
                    );
                s.report('stale: captured privately in RAM <=2min; no HTTP');
              },
              enabled: actor == 'A' && s.controlVerified,
            ),
            button(
              'sendStale',
              'Anon · gọi GET bằng phiên A đã đăng xuất',
              'Một GET ảnh 22/11 với phiên A đã thu hồi, trước hết hạn JWT. Không đăng nhập/refresh hoặc xuất token.',
              () async {
                final old = s.stale ?? (throw StateError('No captured lease'));
                const owner = String.fromEnvironment(
                  'NOURA_PROGRESS_CANDIDATE_OWNER_A',
                );
                final v = await old.sendAfterSignOut(
                  userConfirmed: true,
                  ownerId: owner,
                  photoId: progressQaNegativePhoto,
                  expectedSha256: progressQaFixtureSha256,
                );
                s.outcome('old_A_session', v, old.httpStatus, old.semanticCode);
              },
              enabled: actor == 'anon' && s.stale?.available == true,
            ),
            button(
              'sendStaleDirect',
              'Anon · GET Storage cũ sau đăng xuất',
              'Một GET SDK trực tiếp ảnh 22/11 bằng phiên A đã đăng xuất. Chỉ chạy sau khi cache cũ đã hết hiệu lực; phải bị backend từ chối.',
              () async {
                final old =
                    s.staleDirect ?? (throw StateError('No captured lease'));
                const owner = String.fromEnvironment(
                  'NOURA_PROGRESS_CANDIDATE_OWNER_A',
                );
                final v = await old.sendAfterSignOut(
                  userConfirmed: true,
                  ownerId: owner,
                  photoId: progressQaNegativePhoto,
                  expectedSha256: progressQaFixtureSha256,
                );
                s.outcome(
                  'old_A_canonical',
                  v,
                  old.httpStatus,
                  old.semanticCode,
                );
              },
              enabled: actor == 'anon' && s.staleDirect?.available == true,
            ),
            if (faults != null) ...[
              for (final mode in [
                ProgressQaFault.finalizeAck,
                ProgressQaFault.readAckHold,
              ])
                button(
                  'fault:${mode.name}',
                  'Chọn lỗi ${mode.name} · 22/11',
                  mode == ProgressQaFault.finalizeAck
                      ? 'Bỏ ACK inspect ready v3 thật của ảnh 22/11 và chặn một inspect; giữ journal cũ.'
                      : 'Drain GET 2xx thật của ảnh 22/11 rồi giữ hoàn tất lỗi tối đa 90 giây. Về app tải cặp ảnh, đổi phiên, quay lại thả; không dựng payload thành công.',
                  () async {
                    final scope = source!.scope!;
                    faults.arm(
                      mode,
                      actor: scope.ownerId,
                      isCurrent: scope.isCurrent,
                      targetPhoto: progressQaNegativePhoto,
                    );
                  },
                  enabled:
                      actor == 'A' &&
                      faults.mode == ProgressQaFault.none &&
                      !faults.ackInFlight &&
                      !faults.waitingToBlockInspect,
                ),
              button(
                'releaseRead',
                'Thả hoàn tất đọc cũ (lỗi/hủy)',
                'Chỉ thả hoàn tất GET đã drain; không gửi mới, không phục hồi body hoặc URL.',
                () async {
                  faults.releaseHold();
                },
                enabled: faults.holding == ProgressQaFault.readAckHold.name,
              ),
            ],
            for (final line in s.reports) SelectableText(line),
            if (s.busy) const LinearProgressIndicator(),
          ],
        );
      },
    );
  }
}
