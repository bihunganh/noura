import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/noura_buttons.dart';
import '../../../../core/widgets/noura_inline_message.dart';
import '../../../../core/widgets/noura_surface.dart';
import '../../application/progress_controller.dart';
import '../../application/progress_draft_submission.dart';
import '../../application/progress_protocol.dart';
import 'progress_display.dart';

/// Mounting reads no journal and sends nothing. Explicit review can only look
/// up/preview the original pending command; a second action is needed to write.
class ProgressPendingRecoverySection extends StatefulWidget {
  const ProgressPendingRecoverySection({
    required this.controller,
    required this.submission,
    this.compact = false,
    this.showRecovery = true,
    super.key,
  });
  final ProgressController controller;
  final ProgressDraftSubmission submission;
  final bool compact;
  final bool showRecovery;
  static const reviewKey = Key('progress-pending-review');
  static const confirmKey = Key('progress-pending-confirm-original');
  static const cancelKey = Key('progress-pending-cancel-review');
  @override
  State<ProgressPendingRecoverySection> createState() => _RecoveryState();
}

class _RecoveryState extends State<ProgressPendingRecoverySection> {
  PreparedProgressRecovery? ticket;
  final warnings = <String>{};
  String? message;
  bool busy = false;
  int epoch = 0;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(changed);
  }

  void changed() {
    // Controller notifications can occur while an ancestor builds. Always
    // invalidate synchronously; schedule rendering outside that build.
    epoch++;
    ticket = null;
    warnings.clear();
    busy = false;
    message = null;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else if (mounted) {
      setState(() {});
    }
  }

  @override
  void didUpdateWidget(covariant ProgressPendingRecoverySection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller.removeListener(changed);
      widget.controller.addListener(changed);
      changed();
    } else if (!identical(oldWidget.submission, widget.submission)) {
      changed();
    }
  }

  @override
  void dispose() {
    epoch++;
    widget.controller.removeListener(changed);
    super.dispose();
  }

  Future<void> review() async {
    if (busy || !widget.submission.isEnabled) return;
    final generation = ++epoch, submission = widget.submission;
    setState(() {
      busy = true;
      ticket = null;
      warnings.clear();
      message = null;
    });
    try {
      final prepared = await submission.prepareRecovery();
      if (mounted &&
          generation != epoch &&
          !busy &&
          identical(widget.submission, submission) &&
          prepared.alreadyApplied &&
          submission.recoveryIsCurrent(prepared)) {
        setState(() => message = 'Đã xác minh thao tác trước đó đã được lưu.');
      }
      if (!mounted ||
          generation != epoch ||
          !identical(widget.submission, submission)) {
        return;
      }
      setState(() {
        ticket = prepared.canConfirm ? prepared : null;
        message = prepared.canConfirm
            ? 'Chưa lưu thêm thay đổi. Chỉ xác nhận nếu bạn vẫn muốn lưu nội dung bên dưới.'
            : !prepared.hasPending
            ? 'Không có thao tác tiến trình đang chờ trên máy.'
            : prepared.alreadyApplied
            ? 'Đã xác minh thao tác trước đó đã được lưu.'
            : 'Chưa thể xác nhận lại. Yêu cầu vẫn được giữ để kiểm tra.';
      });
    } catch (_) {
      if (mounted && generation == epoch) {
        setState(
          () => message =
              'Chưa thể xem lại thao tác. Hãy tải lại tiến trình rồi kiểm tra lại. Yêu cầu chờ vẫn được giữ nguyên.',
        );
      }
    } finally {
      if (mounted && generation == epoch) setState(() => busy = false);
    }
  }

  Future<void> confirm() async {
    final observed = ticket, submission = widget.submission;
    if (busy ||
        observed == null ||
        !submission.recoveryIsCurrent(observed) ||
        warnings.length != observed.warningCodes.length) {
      return;
    }
    final generation = ++epoch;
    setState(() => busy = true);
    try {
      final result = await submission.confirmRecovery(
        observed,
        userConfirmed: true,
        acknowledgedWarnings: observed.warningCodes,
      );
      // A successful own reload invalidates the old ticket as intended. Its
      // exact applied receipt may still be acknowledged under the SAME lease,
      // provided no replacement action/form currently owns this presentation.
      if (mounted &&
          generation != epoch &&
          !busy &&
          identical(widget.submission, submission) &&
          result.outcome == ProgressOutcome.applied &&
          submission.recoverySessionIsCurrent(observed) &&
          widget.controller.state.preview == null) {
        setState(() => message = 'Đã xác minh và lưu thao tác gốc.');
      }
      if (!mounted ||
          generation != epoch ||
          !identical(widget.submission, submission)) {
        return;
      }
      setState(() {
        ticket = null;
        warnings.clear();
        message = result.outcome == ProgressOutcome.applied
            ? 'Đã xác minh và lưu thao tác gốc.'
            : 'Chưa rõ kết quả lưu. Yêu cầu vẫn được giữ để kiểm tra.';
      });
    } catch (_) {
      if (mounted && generation == epoch) {
        setState(() {
          ticket = null;
          warnings.clear();
          message =
              'Chưa rõ kết quả. Hãy kiểm tra trạng thái trước khi xác nhận lại.';
        });
      }
    } finally {
      if (mounted && generation == epoch) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.submission.isEnabled) return const SizedBox.shrink();
    final observed = ticket;
    if (widget.compact && observed == null && message == null && !busy) {
      if (!widget.controller.state.canPrepare) return const SizedBox.shrink();
      if (!widget.showRecovery) return const SizedBox.shrink();
      return TextButton.icon(
        key: ProgressPendingRecoverySection.reviewKey,
        onPressed: review,
        icon: const Icon(Icons.history_rounded),
        label: const Text('Xem yêu cầu lưu đang chờ'),
      );
    }
    return NouraSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Yêu cầu lưu đang chờ',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: AppSpacing.sm),
          const Text(
            'Kiểm tra nội dung trước khi xác nhận. Đóng mục này vẫn giữ lần lưu đang chờ.',
          ),
          if (message != null) ...[
            const SizedBox(height: AppSpacing.sm),
            NouraInlineMessage(
              tone: NouraMessageTone.information,
              message: message!,
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          if (observed == null)
            NouraOutlinedButton(
              key: ProgressPendingRecoverySection.reviewKey,
              label: 'Xem lại yêu cầu',
              isLoading: busy,
              onPressed: busy || !widget.controller.state.canPrepare
                  ? null
                  : review,
            )
          else ...[
            Text(observed.title, style: Theme.of(context).textTheme.titleSmall),
            Text(progressSummaryDisplay(observed.summary)),
            for (final code in observed.warningCodes)
              CheckboxListTile(
                title: Text(switch (code) {
                  'weight_check' => 'Tôi đã kiểm tra cân nặng bất thường',
                  'waist_check' => 'Tôi đã kiểm tra vòng eo bất thường',
                  _ => 'Tôi đã kiểm tra cảnh báo: $code',
                }),
                value: warnings.contains(code),
                onChanged: busy
                    ? null
                    : (value) => setState(() {
                        if (value == true) {
                          warnings.add(code);
                        } else {
                          warnings.remove(code);
                        }
                      }),
              ),
            const SizedBox(height: AppSpacing.sm),
            NouraPrimaryButton(
              key: ProgressPendingRecoverySection.confirmKey,
              label: 'Xác nhận lại lần lưu này',
              isLoading: busy,
              onPressed:
                  busy ||
                      warnings.length != observed.warningCodes.length ||
                      !widget.submission.recoveryIsCurrent(observed)
                  ? null
                  : confirm,
            ),
            NouraOutlinedButton(
              key: ProgressPendingRecoverySection.cancelKey,
              label: 'Đóng bản xem lại',
              onPressed: busy
                  ? null
                  : () => setState(() {
                      epoch++;
                      ticket = null;
                      warnings.clear();
                      message =
                          'Đã đóng bản xem lại. Yêu cầu chờ vẫn được giữ nguyên.';
                    }),
            ),
          ],
        ],
      ),
    );
  }
}
