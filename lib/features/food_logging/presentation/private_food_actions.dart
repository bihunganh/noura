import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/application/auth_controller.dart';
import '../../auth/domain/auth_models.dart';
import '../../nutrition_diary/application/nutrition_diary_controller.dart';
import '../data/private_food_gateway.dart';
import '../domain/private_food.dart';

enum ArchiveOutcome { removed, refresh }

/// Show the current definition, not a stale search result. A single
/// confirmation is bound to the version read while opening the dialog.
class PrivateFoodArchiveDialog extends ConsumerStatefulWidget {
  const PrivateFoodArchiveDialog({
    super.key,
    required this.id,
    required this.session,
    required this.port,
  });

  final String id;
  final AuthSessionState session;
  final PrivateFoodArchivePort port;

  @override
  ConsumerState<PrivateFoodArchiveDialog> createState() =>
      _ArchiveDialogState();
}

class _ArchiveDialogState extends ConsumerState<PrivateFoodArchiveDialog> {
  PrivateFood? snapshot;
  bool failed = false;
  bool saving = false;

  bool get current =>
      mounted &&
      widget.session.status == AuthStatus.signedInComplete &&
      widget.session.userId != null &&
      identical(widget.session, ref.read(authControllerProvider).session) &&
      identical(widget.port, ref.read(privateFoodPortProvider)) &&
      ref.read(authenticationGatewayProvider).currentSession?.userId ==
          widget.session.userId;

  @override
  void initState() {
    super.initState();
    Future.microtask(_read);
  }

  Future<void> _read() async {
    if (!current) return;
    try {
      final food = await widget.port
          .read(widget.session.userId!, (id: widget.id, label: '', grams: ''))
          .timeout(ref.read(nutritionDiaryTimeoutProvider));
      if (!current) return;
      if (food.id != widget.id || food.version == null) {
        throw StateError('Món đã thay đổi.');
      }
      setState(() => snapshot = food);
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  Future<void> _confirm() async {
    final food = snapshot;
    if (food == null || saving || !current) return;
    setState(() => saving = true);
    ArchiveOutcome result;
    try {
      await widget.port
          .archive(widget.session.userId!, food)
          .timeout(ref.read(nutritionDiaryTimeoutProvider));
      result = ArchiveOutcome.removed;
    } catch (_) {
      // A lost reply may still have archived the food. Reload before reuse.
      result = ArchiveOutcome.refresh;
    }
    if (!mounted) return;
    if (ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop(current ? result : null);
    } else {
      setState(() {
        saving = false;
        failed = true;
        snapshot = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(authControllerProvider.select((a) => a.session));
    ref.watch(privateFoodPortProvider);
    final food = snapshot;
    final valid = current;
    return PopScope<ArchiveOutcome>(
      canPop: !saving,
      child: AlertDialog(
        scrollable: true,
        title: Text(
          !valid
              ? 'Phiên đã thay đổi'
              : failed
              ? 'Không mở được món'
              : 'Xóa khỏi Món của tôi?',
        ),
        content: !valid
            ? const Text('Hãy mở lại danh sách món của bạn.')
            : failed
            ? const Text(
                'Món có thể đã thay đổi hoặc không còn trong danh sách.',
              )
            : food == null
            ? const LinearProgressIndicator(semanticsLabel: 'Đang tải món')
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    food.name,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  if (food.brand.isNotEmpty) Text(food.brand),
                  const SizedBox(height: 10),
                  const Text('Các bữa đã ghi vẫn giữ nguyên.'),
                  if (saving)
                    const LinearProgressIndicator(
                      semanticsLabel: 'Đang xóa món',
                    ),
                ],
              ),
        actions: [
          TextButton(
            key: const Key('private-archive-cancel'),
            onPressed: saving
                ? null
                : () => Navigator.of(
                    context,
                  ).pop(valid && failed ? ArchiveOutcome.refresh : null),
            child: Text(
              !valid
                  ? 'Đóng'
                  : failed
                  ? 'Tải lại'
                  : 'Hủy',
            ),
          ),
          if (valid && food != null && !failed)
            FilledButton(
              key: const Key('private-archive-confirm'),
              onPressed: saving ? null : _confirm,
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
                foregroundColor: Theme.of(context).colorScheme.onError,
              ),
              child: const Text('Xóa món'),
            ),
        ],
      ),
    );
  }
}
