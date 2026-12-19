import 'package:flutter/material.dart';
import '../../../core/theme/appearance.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/noura_buttons.dart';
import '../../../core/widgets/noura_page.dart';
import '../../auth/application/auth_controller.dart';
import '../../auth/domain/auth_models.dart';
import '../../profile/domain/nickname_validator.dart';
import 'm6_1c_account_sections.dart';

class AccountPage extends ConsumerWidget {
  const AccountPage({super.key, this.restricted = false});
  final bool restricted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final session = auth.session;
    if (!session.onboardingComplete) return const SizedBox.shrink();
    final name = session.nickname?.trim() ?? '';

    return NouraPage(
      title: 'Hồ sơ cá nhân',
      scrollable: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          M61cProfileHeroCard(
            displayName: name,
            isRestricted: restricted,
            isSubmitting: auth.isSubmitting,
            onEditPressed: () => _handleEditName(context, ref, session),
          ),
          const SizedBox(height: AppSpacing.lg),
          if (!restricted) ...[
            M61cProfileSectionCard(
              title: 'Hoạt động của bạn',
              rows: [
                M61cProfileRowData(
                  icon: Icons.menu_book_rounded,
                  title: 'Nhật ký bữa ăn',
                  subtitle: 'Bữa ăn & năng lượng mỗi ngày',
                  onTap: () => context.goNamed(AppRoutes.diaryName),
                ),
                M61cProfileRowData(
                  icon: Icons.fitness_center_rounded,
                  title: 'Tập luyện',
                  subtitle: 'Buổi tập & kỷ lục cá nhân',
                  onTap: () => context.pushNamed(AppRoutes.workoutName),
                ),
                M61cProfileRowData(
                  icon: Icons.insights_rounded,
                  title: 'Tổng kết giai đoạn',
                  subtitle: 'Xem & xuất theo giai đoạn',
                  onTap: () => context.pushNamed(AppRoutes.reviewName),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
          ],
          if (!restricted)
            M61cProfileSectionCard(
              title: 'Cài đặt',
              rows: [
                M61cProfileRowData(
                  icon: ref.watch(appearanceProvider).icon,
                  title: 'Giao diện',
                  subtitle: ref.watch(appearanceProvider).label,
                  onTap: () => chooseAppearance(context, ref),
                ),
                M61cProfileRowData(
                  icon: Icons.schedule_rounded,
                  title: 'Múi giờ tập luyện',
                  subtitle: 'Đổi múi giờ ghi buổi tập',
                  onTap: () => context.pushNamed(AppRoutes.workoutSettingsName),
                ),
              ],
            ),
          const SizedBox(height: AppSpacing.lg),
          NouraOutlinedButton(
            key: const Key('profile-sign-out'),
            leadingIcon: Icons.logout_rounded,
            label: 'Đăng xuất',
            isLoading: auth.isSubmitting,
            onPressed: auth.isSubmitting
                ? null
                : () => _handleSignOut(context, ref, session),
          ),
          const SizedBox(height: AppSpacing.lg),
        ],
      ),
    );
  }

  Future<void> _handleEditName(
    BuildContext context,
    WidgetRef ref,
    AuthSessionState session,
  ) async {
    final updated = await showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(session: session),
    );
    if (updated == null ||
        !context.mounted ||
        !identical(ref.read(authControllerProvider).session, session)) {
      return;
    }
    final ok = await ref
        .read(authControllerProvider.notifier)
        .editProfileNickname(updated, session);
    if (!context.mounted ||
        ref.read(authControllerProvider).session.userId != session.userId) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Đã cập nhật tên hiển thị.'
              : 'Chưa xác nhận được thay đổi. Hãy kiểm tra lại hồ sơ.',
        ),
      ),
    );
  }

  Future<void> _handleSignOut(
    BuildContext context,
    WidgetRef ref,
    AuthSessionState session,
  ) async {
    final success = await ref.read(authControllerProvider.notifier).signOut();
    if (!context.mounted) return;
    if (success) {
      context.goNamed(AppRoutes.welcomeName);
    } else if (identical(ref.read(authControllerProvider).session, session)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Chưa đăng xuất được. Vui lòng thử lại.')),
      );
    }
  }
}

class _NameDialog extends ConsumerStatefulWidget {
  const _NameDialog({required this.session});
  final AuthSessionState session;

  @override
  ConsumerState<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends ConsumerState<_NameDialog> {
  late final _name = TextEditingController(text: widget.session.nickname);
  final _form = GlobalKey<FormState>();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    if (_form.currentState!.validate()) {
      Navigator.of(context).pop(NicknameValidator.normalize(_name.text));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!identical(ref.watch(authControllerProvider).session, widget.session)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) {
          Navigator.of(context).pop();
        }
      });
      return const SizedBox.shrink();
    }
    return AlertDialog(
      scrollable: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.dialog),
      ),
      title: const Text('Sửa tên hiển thị'),
      content: Form(
        key: _form,
        child: TextFormField(
          key: const Key('profile-name'),
          controller: _name,
          autofocus: true,
          validator: NicknameValidator.validate,
          decoration: const InputDecoration(
            labelText: 'Tên hiển thị',
            helperText: 'Từ 2 đến 24 ký tự',
            errorMaxLines: 3,
          ),
          onFieldSubmitted: (_) => _save(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Hủy'),
        ),
        FilledButton(onPressed: _save, child: const Text('Lưu tên')),
      ],
    );
  }
}
