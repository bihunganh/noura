import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../progress/application/progress_submission_providers.dart';
import '../../workout/application/workout_host_providers.dart';
import '../application/module_request.dart';
import '../domain/assistant_intent.dart';
import 'module_action_editor.dart';

/// Imperative in-memory page. Never serialize text, IDs or previews into a URL,
/// restoration state, route settings, analytics or the chat history.
Future<bool> openModuleAction(
  BuildContext context,
  ModuleRequest request,
) async {
  if (!request.scope.current) return false;
  return await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(builder: (_) => _ModuleHost(request: request)),
      ) ==
      true;
}

class _ModuleHost extends ConsumerWidget {
  const _ModuleHost({required this.request});
  final ModuleRequest request;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = request.scope;
    return ListenableBuilder(
      listenable: scope.controller,
      builder: (context, _) {
        if (!scope.current) {
          return const _Closed(
            'Phiên hoặc khoảng Tổng kết đã đổi. Hãy quay lại và hỏi lại.',
          );
        }
        return Consumer(
          builder: (context, ref, _) {
            if (request.intent == AssistantIntent.weight) {
              final submission = ref.watch(assistantWeightSubmissionProvider);
              if (submission.policy.manualRecordsOnly ||
                  !submission.isEnabled) {
                return const _Closed(
                  'Chưa bật quyền lưu chỉ số. Bạn có thể xem dữ liệu trong Tiến trình.',
                );
              }
              return ModuleActionEditor(
                key: ObjectKey(submission),
                request: request,
                submission: submission,
              );
            }
            if (!ref.watch(workoutWriteEnabledProvider) ||
                ref.watch(workoutWriteGatewayProvider) == null) {
              return const _Closed(
                'Chưa bật quyền ghi buổi tập. Bạn có thể xem Lịch sử tập.',
              );
            }
            final host = ref.watch(workoutHostControllerProvider);
            if (host == null) {
              return const _Closed('Chưa kết nối được Lịch sử tập.');
            }
            return ListenableBuilder(
              listenable: host,
              builder: (context, _) => ModuleActionEditor(
                key: ObjectKey(host),
                request: request,
                workspace: host.workspace,
                workoutPhase: host.phase,
              ),
            );
          },
        );
      },
    );
  }
}

class _Closed extends StatelessWidget {
  const _Closed(this.message);
  final String message;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Trợ lý NOURA')),
    body: SafeArea(
      child: Padding(padding: const EdgeInsets.all(24), child: Text(message)),
    ),
  );
}
