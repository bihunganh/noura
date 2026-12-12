import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/auth/application/auth_controller.dart';
import '../features/progress/application/progress_host_providers.dart';
import '../features/progress/application/progress_runtime_policy.dart';
import '../features/progress/data/progress_candidate_faults.dart';
import 'progress_candidate_qa_probes.dart';
import '../core/config/progress_candidate_qa_targets.dart';
import '../features/progress/application/progress_submission_providers.dart';
import 'progress_candidate_extended_qa_panel.dart';

const _photoHash =
    '421b1b915e8addee241b9956f703cb7f97093fdaf09d1631826fa8a181e3df8c';
const _ownerA = String.fromEnvironment('NOURA_PROGRESS_CANDIDATE_OWNER_A');
const _ownerB = String.fromEnvironment('NOURA_PROGRESS_CANDIDATE_OWNER_B');

/// Explicit candidate bootstrap wrapper. Opening/mounting never dispatches QA.
/// It is available on signed-out Welcome too, for true no-user-JWT probes.
class ProgressCandidateQaShell extends ConsumerStatefulWidget {
  const ProgressCandidateQaShell({required this.child, super.key});
  final Widget child;
  @override
  ConsumerState<ProgressCandidateQaShell> createState() => _QaShellState();
}

class _QaShellState extends ConsumerState<ProgressCandidateQaShell> {
  bool open = false;
  bool opened = false;
  final extended = ProgressExtendedQaSession();
  @override
  void dispose() {
    extended.dispose();
    super.dispose();
  }

  final attempted = <ProgressQaNegativeProbe>{};
  final reports = <String>[];
  @override
  Widget build(BuildContext context) {
    if (!kDebugMode ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android ||
        !progressCandidateQaLauncherEnabled) {
      return widget.child;
    }
    // Keep the explicitly opened QA's original session/fault leases alive while
    // returning to normal app screens; watch alone dispatches no SDK operation.
    if (opened && progressCandidateExtendedQaEnabled) {
      ref.watch(progressSdkSessionSourceProvider);
      ref.watch(progressMutationGatewayProvider);
    }
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          if (open)
            Positioned.fill(
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                home: _QaPanel(
                  attempted: attempted,
                  reports: reports,
                  extended: extended,
                  close: () => setState(() => open = false),
                ),
              ),
            )
          else
            Positioned(
              top: MediaQuery.paddingOf(context).top + 8,
              right: 8,
              child: Material(
                borderRadius: BorderRadius.circular(12),
                child: TextButton(
                  onPressed: () => setState(() {
                    open = true;
                    opened = true;
                  }),
                  child: const Text('M3 QA'),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _QaPanel extends ConsumerStatefulWidget {
  const _QaPanel({
    required this.attempted,
    required this.reports,
    required this.close,
    required this.extended,
  });
  final Set<ProgressQaNegativeProbe> attempted;
  final List<String> reports;
  final VoidCallback close;
  final ProgressExtendedQaSession extended;
  @override
  ConsumerState<_QaPanel> createState() => _QaPanelState();
}

class _QaPanelState extends ConsumerState<_QaPanel> {
  ProgressCandidateQaProbe? active;
  bool busy = false;
  @override
  void dispose() {
    active?.close();
    super.dispose();
  }

  Future<void> runProbe(ProgressQaNegativeProbe kind) async {
    if (busy ||
        widget.extended.busy ||
        widget.extended.halted ||
        widget.attempted.contains(kind)) {
      return;
    }
    final config = ref.read(progressRuntimeConfigProvider);
    final source = ref.read(progressSdkSessionSourceProvider);
    if (config == null || source == null) return;
    setState(() {
      busy = true;
      widget.attempted.add(kind);
    });
    try {
      final probe = ProgressCandidateQaProbe.fromCandidate(
        config: config,
        client: ref.read(supabaseClientProvider),
        source: source,
        policy: ref.read(progressRuntimePolicyProvider),
        anonymous: kind == ProgressQaNegativeProbe.anonymousRead,
      );
      active = probe;
      final outcome = await probe.run(
        probe: kind,
        ownerId: _ownerA,
        photoId: progressQaRetainedPhotoId,
        expectedSha256: kind == ProgressQaNegativeProbe.ownerRead
            ? _photoHash
            : null,
      );
      if (mounted) {
        setState(
          () => widget.reports.add(
            '${kind.name}: ${outcome.name}; HTTP ${probe.httpStatus}; code ${probe.semanticCode ?? "none"}',
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => widget.reports.add(
            '${kind.name}: local_or_scope_failure; not a backend denial',
          ),
        );
      }
    } finally {
      active?.close();
      active = null;
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(authControllerProvider);
    final policy = ref.watch(progressRuntimePolicyProvider);
    final source = ref.watch(progressSdkSessionSourceProvider);
    final client = ref.watch(supabaseClientProvider);
    final faults = policy.requestBudget?.qaFaults;
    return ListenableBuilder(
      listenable: Listenable.merge([?source, widget.extended]),
      builder: (context, _) {
        final scope = source?.scope;
        final actor = scope?.ownerId == _ownerA
            ? 'A'
            : scope?.ownerId == _ownerB
            ? 'B'
            : client.auth.currentSession == null
            ? 'anon'
            : 'waiting';
        return Scaffold(
          appBar: AppBar(
            title: const Text('M3 QA · candidate'),
            actions: [
              TextButton(
                onPressed: busy ? null : widget.close,
                child: const Text('Về app'),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text('Phiên: $actor. Không tự chạy khi mở màn.'),
              const Text(
                'Đích đọc cố định: ảnh thử A ngày 29/11, ready v3. Mỗi probe tối đa một lần/process. Không hiển thị ảnh, URL, key hay token.',
              ),
              const SizedBox(height: 12),
              for (final item in <(ProgressQaNegativeProbe, String, bool)>[
                (
                  ProgressQaNegativeProbe.ownerRead,
                  'Đọc đối chứng A + kiểm SHA',
                  actor == 'A',
                ),
                (
                  ProgressQaNegativeProbe.foreignRead,
                  'B đọc trực tiếp ảnh A',
                  actor == 'B',
                ),
                (
                  ProgressQaNegativeProbe.anonymousRead,
                  'Anon đọc trực tiếp ảnh A',
                  actor == 'anon',
                ),
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: FilledButton(
                    onPressed:
                        !busy && item.$3 && !widget.attempted.contains(item.$1)
                        ? () => runProbe(item.$1)
                        : null,
                    child: Text(item.$2),
                  ),
                ),
              const Text(
                'maskedNotFound không tự tính PASS: cần đối chứng A thành công, đúng object ready còn tồn tại và phiên B hợp lệ. authenticationRejected cũng tách riêng.',
              ),
              if (faults != null)
                ListenableBuilder(
                  listenable: faults,
                  builder: (context, _) {
                    final canArm =
                        !busy &&
                        !widget.extended.busy &&
                        !widget.extended.halted &&
                        actor == 'A' &&
                        scope != null &&
                        policy.allowsMutationOwner(scope.ownerId) &&
                        faults.mode == ProgressQaFault.none &&
                        !faults.waitingToBlockInspect &&
                        !faults.ackInFlight;
                    void arm(ProgressQaFault mode) {
                      if (widget.extended.busy || widget.extended.halted) {
                        return;
                      }
                      try {
                        faults.arm(
                          mode,
                          actor: scope!.ownerId,
                          isCurrent: scope.isCurrent,
                        );
                      } catch (_) {
                        setState(
                          () => widget.reports.add('fault_arm_rejected'),
                        );
                      }
                    }

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Divider(),
                        Text(
                          'Lỗi đang chọn: ${faults.mode.name}. Chờ chặn inspect: ${faults.waitingToBlockInspect}.',
                        ),
                        const Text(
                          'Các nút dưới chỉ chọn lỗi, chưa ghi dữ liệu. Về app và xác nhận thao tác như bình thường. Không dùng lỗi ACK với ảnh 29/11 được giữ lại.',
                        ),
                        OutlinedButton(
                          onPressed: canArm
                              ? () => arm(ProgressQaFault.offlineReads)
                              : null,
                          child: const Text(
                            'Chặn tải ảnh trước gửi (offline giả lập)',
                          ),
                        ),
                        OutlinedButton(
                          onPressed: canArm
                              ? () => arm(ProgressQaFault.uploadAck)
                              : null,
                          child: const Text(
                            'Bỏ ACK upload thật + chặn inspect kế tiếp',
                          ),
                        ),
                        OutlinedButton(
                          onPressed: canArm
                              ? () => arm(ProgressQaFault.removeAck)
                              : null,
                          child: const Text(
                            'Bỏ ACK xóa thật + chặn inspect kế tiếp',
                          ),
                        ),
                        OutlinedButton(
                          onPressed: busy ? null : faults.disarm,
                          child: const Text('Tắt lỗi; không gửi lại lệnh'),
                        ),
                        const Text(
                          'Offline giả lập chưa chứng minh mất mạng Android thật. Lỗi ACK chỉ xảy ra sau phản hồi 2xx thật; journal được giữ để mở lại/đối soát cùng ID. Không sửa journal.',
                        ),
                        for (final event in faults.events) Text(event),
                      ],
                    );
                  },
                ),
              const Divider(),
              for (final report in widget.reports) SelectableText(report),
              if (progressCandidateExtendedQaEnabled)
                ProgressCandidateExtendedQaPanel(
                  session: widget.extended,
                  actor: actor,
                ),
              if (busy) const LinearProgressIndicator(),
            ],
          ),
        );
      },
    );
  }
}
