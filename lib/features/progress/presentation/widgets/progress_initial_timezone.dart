import 'package:flutter/material.dart';

import '../../../../core/widgets/noura_buttons.dart';
import '../../../../core/widgets/noura_surface.dart';
import '../../application/progress_draft_submission.dart';
import '../../application/progress_protocol.dart';

/// The host keys this form by submission and exact view state. A reload or
/// session replacement discards its in-memory preview and any old messages.
class ProgressInitialTimezone extends StatefulWidget {
  const ProgressInitialTimezone({required this.submission, super.key});
  final ProgressDraftSubmission submission;

  @override
  State<ProgressInitialTimezone> createState() =>
      _ProgressInitialTimezoneState();
}

class _ProgressInitialTimezoneState extends State<ProgressInitialTimezone> {
  static const _vietnam = 'Asia/Ho_Chi_Minh';
  String _zone = _vietnam;
  PreparedProgressTimezone? _preview;
  bool _busy = false;
  bool _pending = false;
  String? _message;

  Future<void> _run({bool check = false}) async {
    final flow = widget.submission;
    if (!mounted || _busy || !flow.canSetupTimezone) return;
    final ticket = _preview;
    setState(() {
      _busy = true;
      _message = null;
      _preview = null;
    });
    try {
      if (check) {
        // Explicit receipt lookup only. Never renew or dispatch a pending row.
        final result = await flow.reconcile();
        _pending = result != null;
        _message = result == null
            ? 'Không tìm thấy yêu cầu đang chờ trên máy.'
            : result.outcome == ProgressOutcome.applied
            ? 'Đã xác minh lần lưu trước. Đang cập nhật tiến trình.'
            : 'Chưa xác minh được lần lưu trước. Không gửi lại yêu cầu.';
      } else if (ticket == null) {
        _preview = await flow.prepareTimezone(_zone.trim());
      } else {
        _pending = true;
        final result = await flow.confirmTimezone(ticket, userConfirmed: true);
        if (result != ProgressOutcome.applied) {
          _message = 'Chưa xác nhận lưu múi giờ. Hãy kiểm tra lần lưu trước.';
        }
      }
    } on ProgressSetupPending {
      _pending = true;
      _message = 'Có yêu cầu đang chờ. Hãy kiểm tra lần lưu trước.';
    } catch (_) {
      _message = check || ticket != null
          ? 'Chưa xác minh được kết quả. Kiểm tra lần lưu trước khi có mạng.'
          : 'Chưa xem trước được múi giờ. Kiểm tra tên múi giờ và tải lại.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    return NouraSurface(
      key: const Key('progress-initial-timezone'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Đặt múi giờ cho Tiến trình',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          const Text(
            'Múi giờ xác định ngày ghi số đo, giai đoạn và ảnh của bạn.',
          ),
          const SizedBox(height: 12),
          if (preview != null) ...[
            const Text('Kiểm tra trước khi lưu'),
            Text(
              preview.timezone == _vietnam
                  ? 'Việt Nam (UTC+7) · ${preview.timezone}'
                  : preview.timezone,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ] else if (!_pending)
            TextFormField(
              initialValue: _zone,
              enabled: !_busy,
              onChanged: (value) => _zone = value,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(
                labelText: 'Múi giờ',
                helperText:
                    'Việt Nam (UTC+7). Nếu ở nơi khác, nhập tên múi giờ IANA.',
                helperMaxLines: 4,
              ),
            ),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(_message!, semanticsLabel: _message),
            ),
          const SizedBox(height: 12),
          if (!_pending)
            NouraPrimaryButton(
              label: preview == null
                  ? 'Xem trước múi giờ'
                  : 'Xác nhận lưu múi giờ',
              isLoading: _busy,
              onPressed: _busy ? null : () => _run(),
            ),
          if (preview != null)
            TextButton(
              onPressed: _busy ? null : () => setState(() => _preview = null),
              child: const Text('Chỉnh lại'),
            )
          else
            TextButton(
              onPressed: _busy ? null : () => _run(check: true),
              child: const Text('Kiểm tra lần lưu múi giờ trước'),
            ),
        ],
      ),
    );
  }
}
