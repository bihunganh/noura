import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/noura_buttons.dart';
import '../../../../core/widgets/noura_inline_message.dart';
import '../../../../core/widgets/noura_surface.dart';
import '../../application/progress_photo_entry_controller.dart';
import '../../data/progress_native_photo_picker.dart';
import '../../domain/progress.dart';

/// Standalone presentation section for local private photo selection, inline
/// preview, explicit date binding, explicit save confirmation, and pending
/// photo reconciliation.
///
/// Caller owns [controller] and all underlying service lifecycles. This widget
/// never disposes [controller] or injected services, never maintains
/// independent async busy/success/error state, never reads original photo
/// bytes or global [ImageCache], and disposes only its own [ui.Image] preview
/// clones safely across the frame lifecycle.
class ProgressPhotoEntrySection extends StatefulWidget {
  const ProgressPhotoEntrySection({required this.controller, super.key});

  final ProgressPhotoEntryController controller;

  static const rootKey = Key('progress-photo-entry-section');
  static const closedGateKey = Key('progress-photo-entry-closed-gate');
  static const dateFieldKey = Key('progress-photo-entry-date-field');
  static const statusMessageKey = Key('progress-photo-entry-status');
  static const busyNoticeKey = Key('progress-photo-entry-busy');
  static const pickButtonKey = Key('progress-photo-entry-pick');
  static const previewCardKey = Key('progress-photo-entry-preview-card');
  static const previewImageKey = Key('progress-photo-entry-preview-image');
  static const unsavedBadgeKey = Key('progress-photo-entry-unsaved-badge');
  static const previewMetaKey = Key('progress-photo-entry-preview-meta');
  static const normalizationNoticeKey = Key(
    'progress-photo-entry-normalization-notice',
  );
  static const confirmButtonKey = Key('progress-photo-entry-confirm');
  static const cancelPreviewButtonKey = Key(
    'progress-photo-entry-cancel-preview',
  );
  static const recoverySectionKey = Key('progress-photo-entry-recovery');
  static const reconcileButtonKey = Key('progress-photo-entry-reconcile');

  @override
  State<ProgressPhotoEntrySection> createState() =>
      _ProgressPhotoEntrySectionState();
}

class _ProgressPhotoEntrySectionState extends State<ProgressPhotoEntrySection> {
  late final TextEditingController _dateController;

  ProgressPickedPhoto? _clonedSource;
  ui.Image? _previewClone;
  final List<ui.Image> _retiredClones = <ui.Image>[];
  bool _retireDisposalScheduled = false;

  ProgressDate? _lastSyncedDate;
  String? _dateError;
  bool _inLocalDateGesture = false;

  @override
  void initState() {
    super.initState();
    final initial = widget.controller.state;
    _lastSyncedDate = initial.date;
    _dateController = TextEditingController(
      text: initial.phase == ProgressPhotoEntryPhase.locked
          ? ''
          : (initial.date?.value ?? ''),
    );
    _syncPreviewClone(initial, forceReplace: true);
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(covariant ProgressPhotoEntrySection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller.removeListener(_onControllerChanged);
      final next = widget.controller.state;
      _dateError = null;
      _lastSyncedDate = next.date;
      _setDateFieldText(
        next.phase == ProgressPhotoEntryPhase.locked
            ? ''
            : (next.date?.value ?? ''),
      );
      _syncPreviewClone(next, forceReplace: true);
      widget.controller.addListener(_onControllerChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _dateController.dispose();
    _clonedSource = null;
    final active = _previewClone;
    _previewClone = null;
    if (active != null) {
      active.dispose();
    }
    _disposeRetiredClones();
    super.dispose();
  }

  void _retireClone(ui.Image? image) {
    if (image == null) return;
    _retiredClones.add(image);
    if (_retireDisposalScheduled) return;
    _retireDisposalScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _retireDisposalScheduled = false;
      _disposeRetiredClones();
    });
  }

  void _disposeRetiredClones() {
    if (_retiredClones.isEmpty) return;
    final clones = _retiredClones.toList(growable: false);
    _retiredClones.clear();
    for (final clone in clones) {
      clone.dispose();
    }
  }

  bool _shouldShowPreview(ProgressPhotoEntryState state) =>
      (state.phase == ProgressPhotoEntryPhase.preview ||
          state.phase == ProgressPhotoEntryPhase.submitting) &&
      state.preview != null &&
      !state.preview!.isDisposed;

  void _syncPreviewClone(
    ProgressPhotoEntryState state, {
    bool forceReplace = false,
  }) {
    if (!_shouldShowPreview(state)) {
      if (_previewClone != null || _clonedSource != null) {
        final old = _previewClone;
        _previewClone = null;
        _clonedSource = null;
        _retireClone(old);
      }
      return;
    }

    final source = state.preview!;
    if (!forceReplace &&
        identical(_clonedSource, source) &&
        _previewClone != null) {
      return;
    }

    final old = _previewClone;
    final nextClone = source.clonePreview();
    _previewClone = nextClone;
    _clonedSource = nextClone == null ? null : source;
    _retireClone(old);
  }

  void _setDateFieldText(String text) {
    if (_dateController.text == text) return;
    _dateController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  void _syncDateFromController(ProgressPhotoEntryState next) {
    if (_inLocalDateGesture) {
      _lastSyncedDate = next.date;
      return;
    }

    final isLocked = next.phase == ProgressPhotoEntryPhase.locked;
    final isBindingReset =
        isLocked ||
        (next.phase == ProgressPhotoEntryPhase.idle &&
            next.date == null &&
            next.preview == null &&
            next.message == null);

    if (isBindingReset) {
      _dateError = null;
      _lastSyncedDate = null;
      _setDateFieldText('');
      return;
    }

    if (next.date != _lastSyncedDate) {
      _lastSyncedDate = next.date;
      _dateError = null;
      _setDateFieldText(next.date?.value ?? '');
    }
  }

  void _onControllerChanged() {
    if (!mounted) return;
    final next = widget.controller.state;
    _syncPreviewClone(next);
    _syncDateFromController(next);
    setState(() {});
  }

  ProgressDate? _tryParseIsoDate(String value) {
    try {
      return ProgressDate.parse(value);
    } on FormatException {
      return null;
    }
  }

  void _onDateTextChanged(String raw) {
    final controller = widget.controller;
    final state = controller.state;
    if (state.phase == ProgressPhotoEntryPhase.locked ||
        state.isBusy ||
        state.phase == ProgressPhotoEntryPhase.pending) {
      return;
    }

    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      if (state.date == null) {
        if (_dateError != null) {
          setState(() => _dateError = null);
        }
        return;
      }
      _inLocalDateGesture = true;
      try {
        if (state.preview != null ||
            state.phase == ProgressPhotoEntryPhase.saved ||
            state.phase == ProgressPhotoEntryPhase.failed) {
          controller.cancelPreview();
        }
      } finally {
        _inLocalDateGesture = false;
      }
      setState(() {
        _dateError = 'Nhập ngày hợp lệ theo định dạng YYYY-MM-DD.';
      });
      return;
    }

    final parsed = _tryParseIsoDate(trimmed);
    if (parsed == null) {
      _inLocalDateGesture = true;
      try {
        if (state.preview != null ||
            state.phase == ProgressPhotoEntryPhase.saved ||
            state.phase == ProgressPhotoEntryPhase.failed) {
          controller.cancelPreview();
        }
      } finally {
        _inLocalDateGesture = false;
      }
      setState(() {
        _dateError = 'Ngày không hợp lệ. Nhập đúng định dạng YYYY-MM-DD.';
      });
      return;
    }

    if (parsed == state.date &&
        _dateError == null &&
        state.phase == ProgressPhotoEntryPhase.preview) {
      return;
    }

    _inLocalDateGesture = true;
    try {
      final accepted = controller.setDate(parsed);
      setState(() {
        _dateError = accepted
            ? null
            : 'Chưa thể cập nhật ngày trong trạng thái hiện tại.';
      });
    } finally {
      _inLocalDateGesture = false;
    }
  }

  bool _dateTextMatchesState(ProgressPhotoEntryState state) =>
      _dateError == null &&
      state.date != null &&
      _dateController.text.trim() == state.date!.value;

  NouraMessageTone _toneForPhase(ProgressPhotoEntryPhase phase) =>
      switch (phase) {
        ProgressPhotoEntryPhase.saved => NouraMessageTone.success,
        ProgressPhotoEntryPhase.pending => NouraMessageTone.warning,
        ProgressPhotoEntryPhase.failed => NouraMessageTone.error,
        _ => NouraMessageTone.information,
      };

  String? _busyNoticeFor(ProgressPhotoEntryPhase phase) => switch (phase) {
    ProgressPhotoEntryPhase.picking => 'Đang mở bộ chọn ảnh...',
    ProgressPhotoEntryPhase.submitting => 'Đang gửi ảnh lên máy chủ...',
    ProgressPhotoEntryPhase.reconciling =>
      'Đang đối soát trạng thái ảnh chờ...',
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final state = controller.state;
    final textTheme = Theme.of(context).textTheme;
    final isLocked = state.phase == ProgressPhotoEntryPhase.locked;

    return Semantics(
      container: true,
      label: 'Thêm ảnh tiến trình riêng tư',
      child: KeyedSubtree(
        key: ProgressPhotoEntrySection.rootKey,
        child: NouraSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Ảnh tiến trình riêng tư', style: textTheme.titleMedium),
              const SizedBox(height: AppSpacing.sm),
              if (isLocked)
                NouraInlineMessage(
                  key: ProgressPhotoEntrySection.closedGateKey,
                  tone: NouraMessageTone.warning,
                  message: controller.writeGateLabel,
                )
              else
                _buildActiveContent(context, controller, state),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildActiveContent(
    BuildContext context,
    ProgressPhotoEntryController controller,
    ProgressPhotoEntryState state,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final isBusy = state.isBusy;
    final busyNotice = _busyNoticeFor(state.phase);
    final showPreview = _shouldShowPreview(state) && _previewClone != null;
    final canPickNow = controller.canPick && !isBusy && _dateError == null;
    final canConfirmNow =
        controller.canConfirm && !isBusy && _dateTextMatchesState(state);
    final canReconcileNow = controller.canReconcile && !isBusy;
    final showCancelPreview =
        state.phase == ProgressPhotoEntryPhase.preview && !isBusy;

    final rawMessage = state.message;
    final expectedDateText = state.date?.value ?? '';
    final hideObsoleteSaved =
        state.phase == ProgressPhotoEntryPhase.saved &&
        (_dateError != null || _dateController.text.trim() != expectedDateText);
    final visibleMessage =
        rawMessage != null && rawMessage.isNotEmpty && !hideObsoleteSaved
        ? rawMessage
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          key: ProgressPhotoEntrySection.dateFieldKey,
          controller: _dateController,
          enabled: !isBusy && state.phase != ProgressPhotoEntryPhase.pending,
          keyboardType: TextInputType.datetime,
          textInputAction: TextInputAction.done,
          maxLength: 10,
          onChanged: _onDateTextChanged,
          decoration: InputDecoration(
            labelText: 'Ngày ảnh (YYYY-MM-DD)',
            hintText: 'YYYY-MM-DD',
            helperText: 'Để trống để dùng ngày mặc định theo lịch tài khoản.',
            helperMaxLines: 2,
            errorText: _dateError,
            errorMaxLines: 2,
            counterText: '',
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        if (busyNotice != null) ...[
          NouraInlineMessage(
            key: ProgressPhotoEntrySection.busyNoticeKey,
            tone: NouraMessageTone.information,
            message: busyNotice,
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (visibleMessage != null) ...[
          NouraInlineMessage(
            key: ProgressPhotoEntrySection.statusMessageKey,
            tone: _toneForPhase(state.phase),
            message: visibleMessage,
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (showPreview) ...[
          _buildPreviewCard(
            context,
            controller: controller,
            state: state,
            image: _previewClone!,
            canConfirmNow: canConfirmNow,
            showCancelPreview: showCancelPreview,
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        NouraPrimaryButton(
          key: ProgressPhotoEntrySection.pickButtonKey,
          label: 'Chọn ảnh',
          leadingIcon: Icons.photo_library_outlined,
          isLoading: state.phase == ProgressPhotoEntryPhase.picking,
          onPressed: canPickNow ? () => unawaited(controller.pick()) : null,
        ),
        const SizedBox(height: AppSpacing.md),
        Container(
          key: ProgressPhotoEntrySection.recoverySectionKey,
          padding: const EdgeInsets.all(AppSpacing.sm),
          decoration: BoxDecoration(
            color: AppColors.background,
            borderRadius: BorderRadius.circular(AppRadii.card),
            border: Border.all(
              color: state.phase == ProgressPhotoEntryPhase.pending
                  ? AppColors.warning
                  : AppColors.divider,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Đối soát yêu cầu ảnh chờ',
                style: textTheme.titleSmall?.copyWith(
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Chỉ kiểm tra và hoàn tất biên nhận đang chờ trên máy chủ, '
                'không tải lại ảnh gốc và không xóa lệnh chờ.',
                style: textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              NouraOutlinedButton(
                key: ProgressPhotoEntrySection.reconcileButtonKey,
                label: 'Đối soát ảnh chờ',
                leadingIcon: Icons.sync_rounded,
                isLoading: state.phase == ProgressPhotoEntryPhase.reconciling,
                onPressed: canReconcileNow
                    ? () => unawaited(controller.reconcile(userConfirmed: true))
                    : null,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPreviewCard(
    BuildContext context, {
    required ProgressPhotoEntryController controller,
    required ProgressPhotoEntryState state,
    required ui.Image image,
    required bool canConfirmNow,
    required bool showCancelPreview,
  }) {
    final textTheme = Theme.of(context).textTheme;
    final dateText = state.date?.value ?? '—';
    final timezoneText = state.timezone ?? '—';

    return Container(
      key: ProgressPhotoEntrySection.previewCardKey,
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text('Xem trước cục bộ', style: textTheme.titleSmall),
              Container(
                key: ProgressPhotoEntrySection.unsavedBadgeKey,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.xs,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: AppColors.warning.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                  border: Border.all(color: AppColors.warning),
                ),
                child: Text(
                  'Chưa lưu',
                  style: textTheme.labelMedium?.copyWith(
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          LayoutBuilder(
            builder: (context, constraints) {
              final maxWidth = constraints.maxWidth.isFinite
                  ? constraints.maxWidth
                  : 280.0;
              final maxHeight = maxWidth < 340 ? 200.0 : 260.0;
              return Semantics(
                image: true,
                label: 'Xem trước ảnh tiến trình cục bộ chưa lưu',
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadii.control),
                  child: Container(
                    color: AppColors.surfacePrimary,
                    constraints: BoxConstraints(
                      maxWidth: maxWidth,
                      maxHeight: maxHeight,
                      minHeight: 120,
                    ),
                    alignment: Alignment.center,
                    child: RawImage(
                      key: ProgressPhotoEntrySection.previewImageKey,
                      image: image,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: AppSpacing.sm),
          Column(
            key: ProgressPhotoEntrySection.previewMetaKey,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Ngày lưu: $dateText', style: textTheme.bodyMedium),
              const SizedBox(height: 2),
              Text(
                'Múi giờ tài khoản: $timezoneText',
                style: textTheme.bodySmall,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Android đã chuẩn bị đúng bản JPEG này trước khi xem trước '
            '(JPEG ≤ 5 MiB, tối đa 3 ảnh/ngày). Xử lý nằm trên thiết bị nên '
            'không bảo đảm chuẩn hóa phía máy chủ với client bị chỉnh sửa và '
            'không cam kết xóa vĩnh viễn ảnh gốc hay mọi bản sao EXIF trên máy.',
            key: ProgressPhotoEntrySection.normalizationNoticeKey,
            style: textTheme.bodySmall?.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          NouraPrimaryButton(
            key: ProgressPhotoEntrySection.confirmButtonKey,
            label: 'Xác nhận lưu ảnh',
            leadingIcon: Icons.cloud_upload_outlined,
            isLoading: state.phase == ProgressPhotoEntryPhase.submitting,
            onPressed: canConfirmNow
                ? () => unawaited(controller.confirm(userConfirmed: true))
                : null,
          ),
          if (showCancelPreview) ...[
            const SizedBox(height: AppSpacing.xs),
            NouraOutlinedButton(
              key: ProgressPhotoEntrySection.cancelPreviewButtonKey,
              label: 'Bỏ ảnh',
              leadingIcon: Icons.delete_outline_rounded,
              onPressed: controller.cancelPreview,
            ),
          ],
        ],
      ),
    );
  }
}
