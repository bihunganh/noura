import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/noura_buttons.dart';
import '../../../../core/widgets/noura_empty_state.dart';
import '../../../../core/widgets/noura_inline_message.dart';
import '../../../../core/widgets/noura_surface.dart';
import '../../application/progress_private_media_controller.dart';
import '../../domain/progress.dart';

/// Standalone read-only presentation panel for comparing two explicitly
/// selected private progress photos.
///
/// Caller owns [controller] lifecycle and binding. This panel never disposes
/// [controller], never fabricates sessions/metadata, never auto-loads on mount
/// or rebind, never clears the global [ImageCache], and evicts only its own
/// created [MemoryImage] providers on selection change, rebind, expiry, error,
/// lock, loading, controller replacement, or disposal.
class ProgressPrivatePhotoPanel extends StatefulWidget {
  const ProgressPrivatePhotoPanel({required this.controller, super.key});

  final ProgressPrivateMediaController controller;

  static const readOnlyNoticeKey = Key('progress-private-photo-read-only');
  static const lockedKey = Key('progress-private-photo-locked');
  static const unavailableKey = Key('progress-private-photo-unavailable');
  static const emptyKey = Key('progress-private-photo-empty');
  static const contentKey = Key('progress-private-photo-content');
  static const loadingKey = Key('progress-private-photo-loading');
  static const errorMessageKey = Key('progress-private-photo-error');
  static const selectionChangedNoticeKey = Key(
    'progress-private-photo-selection-changed',
  );

  static const firstPhotoDropdownKey = Key(
    'progress-private-photo-first-select',
  );
  static const secondPhotoDropdownKey = Key(
    'progress-private-photo-second-select',
  );
  static const loadPairButtonKey = Key('progress-private-photo-load-pair');

  static const pairContainerKey = Key('progress-private-photo-pair');
  static const sideBySideLayoutKey = Key('progress-private-photo-side-by-side');
  static const verticalLayoutKey = Key('progress-private-photo-vertical');

  static Key photoCardKey(int index) =>
      ValueKey<String>('progress-private-photo-card:$index');
  static Key photoDateLabelKey(int index) =>
      ValueKey<String>('progress-private-photo-date:$index');
  static Key photoDecodeErrorKey(Object cacheIdentity) =>
      ValueKey<(String, Object)>((
        'progress-private-photo-decode-error',
        cacheIdentity,
      ));

  @override
  State<ProgressPrivatePhotoPanel> createState() =>
      _ProgressPrivatePhotoPanelState();
}

class _ProgressPrivatePhotoPanelState extends State<ProgressPrivatePhotoPanel> {
  final Map<Object, MemoryImage> _ownedProviders = <Object, MemoryImage>{};

  late Object _trackedBindingIdentity;
  String? _firstSelectedId;
  String? _secondSelectedId;
  bool _deferredSyncScheduled = false;

  bool get _hasLocalSelection =>
      _firstSelectedId != null || _secondSelectedId != null;

  (ProgressPrivateMediaState, Object) _readController(
    ProgressPrivateMediaController controller,
  ) {
    final state = controller.state;
    final binding = controller.bindingIdentity;
    return (state, binding);
  }

  @override
  void initState() {
    super.initState();
    final (_, binding) = _readController(widget.controller);
    _trackedBindingIdentity = binding;
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(covariant ProgressPrivatePhotoPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller.removeListener(_onControllerChanged);
      _evictAllOwnedProviders();
      _firstSelectedId = null;
      _secondSelectedId = null;
      final (_, binding) = _readController(widget.controller);
      _trackedBindingIdentity = binding;
      widget.controller.addListener(_onControllerChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _evictAllOwnedProviders();
    super.dispose();
  }

  void _evictProvider(MemoryImage provider) {
    PaintingBinding.instance.imageCache.evict(provider, includeLive: true);
    unawaited(provider.evict());
  }

  void _evictAllOwnedProviders() {
    if (_ownedProviders.isEmpty) return;
    final providers = _ownedProviders.values.toList(growable: false);
    _ownedProviders.clear();
    for (final provider in providers) {
      _evictProvider(provider);
    }
  }

  void _retainOnlyProvidersFor(Set<Object> activeCacheIdentities) {
    if (_ownedProviders.isEmpty) return;
    final staleKeys = _ownedProviders.keys
        .where((key) => !activeCacheIdentities.contains(key))
        .toList(growable: false);
    for (final key in staleKeys) {
      final provider = _ownedProviders.remove(key);
      if (provider != null) {
        _evictProvider(provider);
      }
    }
  }

  bool _framesMatchExplicitSelection(
    List<ProgressMediaFrame> frames,
    String? firstId,
    String? secondId,
  ) {
    if (frames.length != 2) return false;
    if (firstId == null || secondId == null || firstId == secondId) {
      return false;
    }
    final loadedA = frames[0].photo.id;
    final loadedB = frames[1].photo.id;
    return (loadedA == firstId && loadedB == secondId) ||
        (loadedA == secondId && loadedB == firstId);
  }

  void _onControllerChanged() {
    if (!mounted) return;
    final (state, binding) = _readController(widget.controller);
    if (!identical(binding, _trackedBindingIdentity)) {
      _trackedBindingIdentity = binding;
      _firstSelectedId = null;
      _secondSelectedId = null;
      _evictAllOwnedProviders();
    } else if (state.phase != ProgressPrivateMediaPhase.ready ||
        state.frames.length != 2 ||
        (_hasLocalSelection &&
            !_framesMatchExplicitSelection(
              state.frames,
              _firstSelectedId,
              _secondSelectedId,
            ))) {
      _evictAllOwnedProviders();
    } else {
      _retainOnlyProvidersFor({
        state.frames[0].cacheIdentity,
        state.frames[1].cacheIdentity,
      });
    }
    setState(() {});
  }

  void _scheduleDeferredBindingReset() {
    if (_deferredSyncScheduled) return;
    _deferredSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _deferredSyncScheduled = false;
      if (!mounted) return;
      final (_, binding) = _readController(widget.controller);
      if (!identical(binding, _trackedBindingIdentity)) {
        setState(() {
          _trackedBindingIdentity = binding;
          _firstSelectedId = null;
          _secondSelectedId = null;
          _evictAllOwnedProviders();
        });
      }
    });
  }

  void _handleSelectionChanged({
    required ProgressPrivateMediaController observed,
    required Object observedBinding,
    required bool isFirst,
    required String? selectedId,
  }) {
    if (!mounted || !identical(widget.controller, observed)) return;
    final (currentState, currentBinding) = _readController(observed);
    if (!identical(currentBinding, observedBinding)) return;
    if (!currentState.canLoad) return;

    final nextFirst = isFirst ? selectedId : _firstSelectedId;
    final nextSecond = isFirst ? _secondSelectedId : selectedId;
    if (nextFirst == _firstSelectedId && nextSecond == _secondSelectedId) {
      return;
    }

    final keepFrames =
        currentState.phase == ProgressPrivateMediaPhase.ready &&
        _framesMatchExplicitSelection(
          currentState.frames,
          nextFirst,
          nextSecond,
        );
    if (!keepFrames) {
      _evictAllOwnedProviders();
    }
    setState(() {
      _firstSelectedId = nextFirst;
      _secondSelectedId = nextSecond;
    });
  }

  Future<void> _handleLoadPair({
    required ProgressPrivateMediaController observed,
    required Object observedBinding,
    required String firstId,
    required String secondId,
  }) async {
    if (!mounted || !identical(widget.controller, observed)) return;
    final (currentState, currentBinding) = _readController(observed);
    if (!identical(currentBinding, observedBinding) || !currentState.canLoad) {
      return;
    }
    _evictAllOwnedProviders();
    await observed.selectPair(firstId, secondId);
    if (!mounted || !identical(widget.controller, observed)) return;
    final (afterState, afterBinding) = _readController(observed);
    if (!identical(afterBinding, observedBinding)) return;
    if (afterState.phase != ProgressPrivateMediaPhase.ready) {
      _evictAllOwnedProviders();
    }
  }

  @override
  Widget build(BuildContext context) {
    final observed = widget.controller;
    final (state, binding) = _readController(observed);
    final bindingDrifted = !identical(binding, _trackedBindingIdentity);
    if (bindingDrifted) {
      _evictAllOwnedProviders();
      _scheduleDeferredBindingReset();
    }

    final effectiveFirst = bindingDrifted ? null : _firstSelectedId;
    final effectiveSecond = bindingDrifted ? null : _secondSelectedId;

    return LayoutBuilder(
      builder: (context, constraints) {
        final content = Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              const NouraInlineMessage(
                key: ProgressPrivatePhotoPanel.readOnlyNoticeKey,
                tone: NouraMessageTone.information,
                message:
                    'Chế độ chỉ đọc ảnh tiến trình riêng tư. Chưa mở tải lên, '
                    'lưu hoặc xóa ảnh.',
              ),
              const SizedBox(height: AppSpacing.md),
              _buildBody(
                context,
                observed: observed,
                state: state,
                binding: binding,
                firstSelectedId: effectiveFirst,
                secondSelectedId: effectiveSecond,
              ),
            ],
          ),
        );
        if (constraints.hasBoundedHeight) {
          return SingleChildScrollView(child: content);
        }
        return content;
      },
    );
  }

  Widget _buildBody(
    BuildContext context, {
    required ProgressPrivateMediaController observed,
    required ProgressPrivateMediaState state,
    required Object binding,
    required String? firstSelectedId,
    required String? secondSelectedId,
  }) {
    if (state.phase != ProgressPrivateMediaPhase.ready) {
      _evictAllOwnedProviders();
    }
    return switch (state.phase) {
      ProgressPrivateMediaPhase.locked => const NouraEmptyState(
        key: ProgressPrivatePhotoPanel.lockedKey,
        icon: Icons.lock_outline_rounded,
        title: 'Ảnh tiến trình đang khóa',
        message:
            'Cần đăng nhập tài khoản hợp lệ để xem và so sánh ảnh tiến trình '
            'riêng tư.',
      ),
      ProgressPrivateMediaPhase.unavailable => NouraEmptyState(
        key: ProgressPrivatePhotoPanel.unavailableKey,
        icon: Icons.link_off_rounded,
        tone: NouraFeedbackTone.information,
        title: 'Nguồn ảnh riêng tư chưa sẵn sàng',
        message: state.message ?? 'Chưa kết nối nguồn ảnh riêng tư.',
      ),
      ProgressPrivateMediaPhase.empty => _buildEmptyState(context, state),
      ProgressPrivateMediaPhase.idle ||
      ProgressPrivateMediaPhase.loading ||
      ProgressPrivateMediaPhase.ready ||
      ProgressPrivateMediaPhase.failed => _buildInteractiveContent(
        context,
        observed: observed,
        state: state,
        binding: binding,
        firstSelectedId: firstSelectedId,
        secondSelectedId: secondSelectedId,
      ),
    };
  }

  Widget _buildEmptyState(
    BuildContext context,
    ProgressPrivateMediaState state,
  ) {
    final countNote = state.choices.isEmpty
        ? 'Chưa có ảnh sẵn sàng nào trong khoảng ngày đang xem.'
        : 'Hiện có ${state.choices.length} ảnh sẵn sàng nhưng chưa đủ hai '
              'ngày khác nhau để so sánh.';
    return NouraSurface(
      key: ProgressPrivatePhotoPanel.emptyKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          NouraEmptyState(
            icon: Icons.photo_library_outlined,
            title: 'Chưa thể so sánh hai mốc ảnh',
            message:
                state.message ?? 'Chưa đủ hai mốc ảnh khác ngày để so sánh.',
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            countNote,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  Widget _buildInteractiveContent(
    BuildContext context, {
    required ProgressPrivateMediaController observed,
    required ProgressPrivateMediaState state,
    required Object binding,
    required String? firstSelectedId,
    required String? secondSelectedId,
  }) {
    final textTheme = Theme.of(context).textTheme;
    final choices = state.choices;
    final validFirst = choices.any((p) => p.id == firstSelectedId)
        ? firstSelectedId
        : null;
    final validSecond = choices.any((p) => p.id == secondSelectedId)
        ? secondSelectedId
        : null;
    final hasAnyLocalSelection = validFirst != null || validSecond != null;
    final isLoading = state.phase == ProgressPrivateMediaPhase.loading;
    final canTriggerLoad =
        state.canLoad && validFirst != null && validSecond != null;

    final framesMatch =
        state.phase == ProgressPrivateMediaPhase.ready &&
        state.frames.length == 2 &&
        (!hasAnyLocalSelection ||
            _framesMatchExplicitSelection(
              state.frames,
              validFirst,
              validSecond,
            ));

    List<(ProgressMediaFrame, MemoryImage)>? displayPair;
    if (framesMatch) {
      final firstFrame = state.frames[0];
      final secondFrame = state.frames[1];
      final firstBytes = firstFrame.imageBytes;
      final secondBytes = secondFrame.imageBytes;
      if (firstBytes != null && secondBytes != null) {
        final firstProvider = _ownedProviders.putIfAbsent(
          firstFrame.cacheIdentity,
          () => MemoryImage(firstBytes),
        );
        final secondProvider = _ownedProviders.putIfAbsent(
          secondFrame.cacheIdentity,
          () => MemoryImage(secondBytes),
        );
        _retainOnlyProvidersFor({
          firstFrame.cacheIdentity,
          secondFrame.cacheIdentity,
        });
        displayPair = [
          (firstFrame, firstProvider),
          (secondFrame, secondProvider),
        ];
      } else {
        _evictAllOwnedProviders();
      }
    } else {
      _evictAllOwnedProviders();
    }

    final selectionDriftedFromLoaded =
        state.phase == ProgressPrivateMediaPhase.ready &&
        state.frames.length == 2 &&
        hasAnyLocalSelection &&
        !framesMatch;

    final message = state.message?.trim();

    return KeyedSubtree(
      key: ProgressPrivatePhotoPanel.contentKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          NouraSurface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'So sánh hai ảnh tiến trình theo ngày',
                  style: textTheme.titleLarge,
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  'Chọn thủ công hai ảnh sẵn sàng ở hai ngày khác nhau. Hệ '
                  'thống không tự chọn ngày gần nhất và không suy luận chỉ số '
                  'cơ thể từ ảnh.',
                  style: textTheme.bodySmall,
                ),
                const SizedBox(height: AppSpacing.md),
                _PhotoChoiceField(
                  key: ProgressPrivatePhotoPanel.firstPhotoDropdownKey,
                  dropdownKey:
                      ValueKey<(ProgressPrivateMediaController, Object)>((
                        observed,
                        binding,
                      )),
                  label: 'Chọn ảnh mốc 1',
                  hint: 'Chưa chọn ảnh mốc 1',
                  value: validFirst,
                  choices: choices,
                  enabled: state.canLoad,
                  onChanged: (value) => _handleSelectionChanged(
                    observed: observed,
                    observedBinding: binding,
                    isFirst: true,
                    selectedId: value,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                _PhotoChoiceField(
                  key: ProgressPrivatePhotoPanel.secondPhotoDropdownKey,
                  dropdownKey:
                      ValueKey<(ProgressPrivateMediaController, Object)>((
                        observed,
                        binding,
                      )),
                  label: 'Chọn ảnh mốc 2',
                  hint: 'Chưa chọn ảnh mốc 2',
                  value: validSecond,
                  choices: choices,
                  enabled: state.canLoad,
                  onChanged: (value) => _handleSelectionChanged(
                    observed: observed,
                    observedBinding: binding,
                    isFirst: false,
                    selectedId: value,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                NouraPrimaryButton(
                  key: ProgressPrivatePhotoPanel.loadPairButtonKey,
                  label: state.phase == ProgressPrivateMediaPhase.failed
                      ? 'Tải lại cặp ảnh'
                      : 'Tải cặp ảnh so sánh',
                  leadingIcon: state.phase == ProgressPrivateMediaPhase.failed
                      ? Icons.refresh_rounded
                      : Icons.compare_rounded,
                  isLoading: isLoading,
                  onPressed: canTriggerLoad
                      ? () => _handleLoadPair(
                          observed: observed,
                          observedBinding: binding,
                          firstId: validFirst,
                          secondId: validSecond,
                        )
                      : null,
                ),
              ],
            ),
          ),
          if (message != null && message.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            NouraInlineMessage(
              key: ProgressPrivatePhotoPanel.errorMessageKey,
              tone: NouraMessageTone.error,
              message: message,
            ),
          ],
          if (isLoading) ...[
            const SizedBox(height: AppSpacing.md),
            const NouraSurface(
              key: ProgressPrivatePhotoPanel.loadingKey,
              child: NouraEmptyState(
                icon: Icons.hourglass_top_rounded,
                isLoading: true,
                title: 'Đang tải cặp ảnh riêng tư',
                message:
                    'Đang đọc hai ảnh đã chọn qua cổng xác thực tạm thời. '
                    'Ảnh cũ (nếu có) đã được gỡ khỏi màn hình.',
              ),
            ),
          ] else if (selectionDriftedFromLoaded) ...[
            const SizedBox(height: AppSpacing.md),
            const NouraInlineMessage(
              key: ProgressPrivatePhotoPanel.selectionChangedNoticeKey,
              tone: NouraMessageTone.information,
              message:
                  'Lựa chọn mốc ảnh đã thay đổi và ảnh cũ đã được ẩn. Nhấn '
                  '"Tải cặp ảnh so sánh" để tải đúng cặp mới.',
            ),
          ] else if (displayPair != null) ...[
            const SizedBox(height: AppSpacing.md),
            _buildPhotoPairComparison(context, displayPair),
          ] else if (state.phase == ProgressPrivateMediaPhase.idle) ...[
            const SizedBox(height: AppSpacing.md),
            const NouraInlineMessage(
              tone: NouraMessageTone.information,
              message:
                  'Hãy chọn hai ảnh ở hai ngày khác nhau rồi nhấn '
                  '"Tải cặp ảnh so sánh".',
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPhotoPairComparison(
    BuildContext context,
    List<(ProgressMediaFrame, MemoryImage)> pair,
  ) {
    return KeyedSubtree(
      key: ProgressPrivatePhotoPanel.pairContainerKey,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final textScale = MediaQuery.textScalerOf(context).scale(1);
          final sideBySide = constraints.maxWidth >= 560 && textScale < 1.5;

          final firstCard = _PrivatePhotoCard(
            key: ProgressPrivatePhotoPanel.photoCardKey(0),
            index: 0,
            slotLabel: 'Mốc trước',
            frame: pair[0].$1,
            provider: pair[0].$2,
          );
          final secondCard = _PrivatePhotoCard(
            key: ProgressPrivatePhotoPanel.photoCardKey(1),
            index: 1,
            slotLabel: 'Mốc sau',
            frame: pair[1].$1,
            provider: pair[1].$2,
          );

          if (sideBySide) {
            return Row(
              key: ProgressPrivatePhotoPanel.sideBySideLayoutKey,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: firstCard),
                const SizedBox(width: AppSpacing.md),
                Expanded(child: secondCard),
              ],
            );
          }
          return Column(
            key: ProgressPrivatePhotoPanel.verticalLayoutKey,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              firstCard,
              const SizedBox(height: AppSpacing.md),
              secondCard,
            ],
          );
        },
      ),
    );
  }
}

class _PhotoChoiceField extends StatelessWidget {
  const _PhotoChoiceField({
    required this.dropdownKey,
    required this.label,
    required this.hint,
    required this.value,
    required this.choices,
    required this.enabled,
    required this.onChanged,
    super.key,
  });

  final Key dropdownKey;
  final String label;
  final String hint;
  final String? value;
  final List<ProgressPhoto> choices;
  final bool enabled;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Semantics(
      container: true,
      label: label,
      child: InputDecorator(
        isEmpty: value == null,
        decoration: InputDecoration(
          labelText: label,
          enabled: enabled,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.xxs,
          ),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSizes.touchTarget),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              key: dropdownKey,
              value: value,
              isExpanded: true,
              itemHeight: null,
              hint: Text(
                hint,
                overflow: TextOverflow.ellipsis,
                style: textTheme.bodyMedium?.copyWith(
                  color: AppColors.textDisabled,
                ),
              ),
              onChanged: enabled ? onChanged : null,
              items: [
                for (final photo in choices)
                  DropdownMenuItem<String>(
                    value: photo.id,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.xs,
                      ),
                      child: Text(
                        '${photo.date.value} · ${photo.id}',
                        overflow: TextOverflow.ellipsis,
                        maxLines: 2,
                        style: textTheme.bodyMedium?.copyWith(
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PrivatePhotoCard extends StatelessWidget {
  const _PrivatePhotoCard({
    required this.index,
    required this.slotLabel,
    required this.frame,
    required this.provider,
    super.key,
  });

  final int index;
  final String slotLabel;
  final ProgressMediaFrame frame;
  final MemoryImage provider;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final photoDate = frame.photo.date.value;
    final imageSemanticLabel = 'Ảnh tiến trình $slotLabel ngày $photoDate';

    return NouraSurface(
      padding: const EdgeInsets.all(AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(
                  '$slotLabel · $photoDate',
                  key: ProgressPrivatePhotoPanel.photoDateLabelKey(index),
                  style: textTheme.titleMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            'Mã ảnh: ${frame.photo.id} · v${frame.photo.version}',
            style: textTheme.bodySmall,
          ),
          const SizedBox(height: AppSpacing.sm),
          Container(
            height: 220,
            width: double.infinity,
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(AppRadii.control),
              border: Border.all(color: AppColors.divider),
            ),
            clipBehavior: Clip.antiAlias,
            child: Image(
              key: ValueKey<Object>(frame.cacheIdentity),
              image: provider,
              fit: BoxFit.contain,
              gaplessPlayback: false,
              semanticLabel: imageSemanticLabel,
              errorBuilder: (context, error, stackTrace) => Center(
                key: ProgressPrivatePhotoPanel.photoDecodeErrorKey(
                  frame.cacheIdentity,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.broken_image_outlined,
                        color: AppColors.textSecondary,
                        size: AppSizes.iconLarge,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Không thể hiển thị ảnh cho mốc ngày $photoDate.',
                        textAlign: TextAlign.center,
                        style: textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
