import '../../../../core/widgets/progress_value_picker.dart';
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
import 'm6_1g_info_toggle.dart';
import 'progress_day_label.dart';
import 'progress_display.dart';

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
  const ProgressPhotoEntrySection({
    required this.controller,
    this.onCompareMetrics,
    super.key,
  });
  final VoidCallback? onCompareMetrics;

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
  static const techInfoButtonKey = Key('progress-photo-tech-info');
  static const entryHelpButtonKey = Key('progress-photo-entry-help');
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

    if (next.firstUpload || next.date != _lastSyncedDate) {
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
            : controller.state.message ??
                  'Chưa thể cập nhật ngày trong trạng thái hiện tại.';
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
    ProgressPhotoEntryPhase.submitting => 'Đang tải ảnh lên…',
    ProgressPhotoEntryPhase.reconciling => 'Đang kiểm tra kết quả tải ảnh…',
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

        child: isLocked
            ? _PhotoAccessGuide(onCompareMetrics: widget.onCompareMetrics)
            : NouraSurface(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Thêm ảnh riêng tư', style: textTheme.titleLarge),
                    const SizedBox(height: 2),
                    const M61gInfoSection(
                      toggleKey: ProgressPhotoEntrySection.entryHelpButtonKey,
                      tooltip: 'Hướng dẫn chọn ảnh',
                      summary: 'Ảnh mới? Chụp bằng camera rồi chọn từ máy.',
                      details:
                          'Chụp trước bằng Máy ảnh rồi chọn ảnh trên máy. NOURA chỉ mở bộ chọn ảnh hoặc tệp của thiết bị.',
                    ),
                    const SizedBox(height: AppSpacing.sm),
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
        rawMessage != null &&
            rawMessage != _dateError &&
            rawMessage.isNotEmpty &&
            !hideObsoleteSaved
        ? rawMessage
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const ProgressDayLabel('Ngày lưu vào nhật ký'),
        TextField(
          minLines: 1,
          maxLines: null,
          key: ProgressPhotoEntrySection.dateFieldKey,
          controller: _dateController,
          enabled:
              !isBusy &&
              !state.firstUpload &&
              state.phase != ProgressPhotoEntryPhase.pending,
          keyboardType: TextInputType.none,
          showCursor: false,
          onTap: () async {
            final day = await pickJournalDay(
              context,
              'Ngày lưu vào nhật ký',
              _dateController.text,
            );
            if (day != null &&
                mounted &&
                identical(controller, widget.controller) &&
                identical(state, controller.state)) {
              _dateController.text = day;
              _onDateTextChanged(day);
            }
          },
          textInputAction: TextInputAction.done,
          maxLength: 10,
          onChanged: _onDateTextChanged,
          decoration: InputDecoration(
            hintMaxLines: 3,
            hintText: 'Chọn ngày',
            suffixIcon: const Icon(Icons.calendar_month_outlined),
            helperText: state.date == null
                ? 'Để trống dùng hôm nay, có thể khác ngày chụp.'
                : 'Ngày lưu có thể khác ngày chụp.',
            helperMaxLines: 4,
            errorText: _dateError,
            errorMaxLines: 4,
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
        if (!showPreview || !controller.policy.privatePhotosOnly)
          NouraPrimaryButton(
            key: ProgressPhotoEntrySection.pickButtonKey,
            label: state.firstUpload ? 'Chọn lại đúng ảnh gốc' : 'Thêm ảnh',
            leadingIcon: Icons.photo_library_outlined,
            isLoading: state.phase == ProgressPhotoEntryPhase.picking,
            onPressed: canPickNow ? () => unawaited(controller.pick()) : null,
          ),
        const SizedBox(height: AppSpacing.md),
        if (!showPreview || !controller.policy.privatePhotosOnly)
          Container(
            key: ProgressPhotoEntrySection.recoverySectionKey,
            padding: const EdgeInsets.all(AppSpacing.sm),
            decoration: BoxDecoration(
              color: AppColors.of(context).background,
              borderRadius: BorderRadius.circular(AppRadii.card),
              border: Border.all(
                color: state.phase == ProgressPhotoEntryPhase.pending
                    ? AppColors.of(context).warning
                    : AppColors.of(context).divider,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  state.firstUpload
                      ? 'Ảnh đã giữ chỗ'
                      : state.phase == ProgressPhotoEntryPhase.pending
                      ? 'Ảnh đang chờ xác nhận'
                      : 'Lần lưu trước bị gián đoạn?',
                  style: textTheme.titleSmall?.copyWith(
                    color: AppColors.of(context).textPrimary,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Kiểm tra lần lưu trước mà không tải lại ảnh gốc.',
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.of(context).textSecondary,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                NouraOutlinedButton(
                  key: ProgressPhotoEntrySection.reconcileButtonKey,
                  label: 'Kiểm tra kết quả',
                  leadingIcon: Icons.sync_rounded,
                  isLoading: state.phase == ProgressPhotoEntryPhase.reconciling,
                  onPressed: canReconcileNow
                      ? () =>
                            unawaited(controller.reconcile(userConfirmed: true))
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
    final dateText = state.date?.displayDay ?? '—';
    final timezoneText = progressTimezoneDisplay(state.timezone);

    return Container(
      key: ProgressPhotoEntrySection.previewCardKey,
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.of(context).background,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(
          color: AppColors.of(context).primary.withValues(alpha: 0.35),
        ),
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
              Text('Xem trước trên máy', style: textTheme.titleSmall),
              Container(
                key: ProgressPhotoEntrySection.unsavedBadgeKey,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.xs + 2,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: AppColors.of(context).warning.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                  border: Border.all(color: AppColors.of(context).warning),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.schedule_rounded,
                      size: 14,
                      color: AppColors.of(context).warning,
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        'Chưa lưu',
                        style: textTheme.labelMedium?.copyWith(
                          color: AppColors.of(context).textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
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
                label: 'Ảnh tiến trình trên thiết bị, chưa lưu',
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadii.control),
                  child: Container(
                    color: AppColors.of(context).surfacePrimary,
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
              Text(
                'Ngày lưu vào nhật ký: $dateText',
                style: textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Múi giờ: $timezoneText · có thể khác ngày chụp',
                style: textTheme.bodySmall?.copyWith(
                  color: AppColors.of(context).textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          M61gInfoSection(
            toggleKey: ProgressPhotoEntrySection.techInfoButtonKey,
            tooltip: 'Chi tiết kỹ thuật ảnh',
            summaryKey: ProgressPhotoEntrySection.normalizationNoticeKey,
            summary:
                'Xử lý trên máy · tối đa 3 ảnh/ngày. Ảnh gốc và thông tin kèm ảnh vẫn còn trên máy.',
            details:
                'Ảnh được chuẩn hóa thành JPEG ≤ 5 MiB ngay trên thiết bị trước khi xem trước. '
                'Xử lý trên máy không bảo đảm chuẩn hóa phía máy chủ nếu ứng dụng bị sửa đổi '
                'và không cam kết xóa vĩnh viễn ảnh gốc hay mọi bản sao EXIF trên máy.',
          ),
          const SizedBox(height: AppSpacing.md),
          NouraPrimaryButton(
            key: ProgressPhotoEntrySection.confirmButtonKey,
            label: state.firstUpload ? 'Xác nhận tải lần đầu' : 'Lưu ảnh',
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

class _PhotoAccessGuide extends StatelessWidget {
  const _PhotoAccessGuide({this.onCompareMetrics});
  final VoidCallback? onCompareMetrics;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    Widget step(IconData icon, String title, String description) => Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: AppColors.of(context).lilac,
            child: Icon(icon, size: 20, color: AppColors.of(context).onAccent),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.titleMedium),
                const SizedBox(height: 2),
                Text(description, style: theme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
    return NouraSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.lock_outline_rounded,
                color: AppColors.of(context).fitnessSuccess,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Hiện chưa thể thêm ảnh riêng tư.',
                  key: ProgressPhotoEntrySection.closedGateKey,
                  style: theme.titleMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Cần đăng nhập, tải được tiến trình và dùng bản Android đã mở quyền ảnh.',
            style: theme.bodyMedium,
          ),
          const SizedBox(height: 10),
          if (onCompareMetrics != null)
            FilledButton.icon(
              key: const Key('photo-compare-measurements'),
              style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: onCompareMetrics,
              icon: const Icon(Icons.compare_arrows_rounded),
              label: const Text('So sánh số đo'),
            )
          else
            Text(
              'Đối chiếu số đo tại Tiến trình → So sánh.',
              style: theme.labelLarge?.copyWith(
                color: AppColors.of(context).fitnessSuccess,
              ),
            ),
          ExpansionTile(
            key: const Key('progress-photo-guide'),
            title: Text('Cách thêm và xem ảnh', style: theme.titleMedium),
            tilePadding: EdgeInsets.zero,
            minTileHeight: 52,
            shape: const Border(),
            children: [
              step(
                Icons.photo_camera_outlined,
                'Mở Máy ảnh',
                'Chụp cùng góc và ánh sáng ở hai ngày khác nhau.',
              ),
              step(
                Icons.photo_library_outlined,
                'Khi được mở quyền',
                'Chọn ảnh trên máy, kiểm tra ngày rồi bấm Lưu ảnh.',
              ),
              step(
                Icons.compare_rounded,
                'Xem trước và sau',
                'Chọn hai ngày khác nhau trong lịch hoặc lưới ảnh.',
              ),
            ],
          ),
        ],
      ),
    );
  }
}
