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
import 'm6_1g_info_toggle.dart';
import 'progress_display.dart';
import 'progress_photo_grid.dart';

/// Standalone read-only presentation panel for comparing two explicitly
/// selected private progress photos.
///
/// Caller owns [controller] lifecycle and binding. This panel never disposes
/// [controller], never fabricates sessions/metadata, never auto-loads on mount
/// or rebind, never clears the global [ImageCache], and evicts only its own
/// created [MemoryImage] providers on selection change, rebind, expiry, error,
/// lock, loading, controller replacement, or disposal.
class ProgressPrivatePhotoPanel extends StatefulWidget {
  const ProgressPrivatePhotoPanel({
    required this.controller,
    this.onCompare,
    this.onDelete,
    super.key,
  });
  final ValueChanged<ProgressPhoto?>? onCompare;
  final ValueChanged<ProgressPhoto>? onDelete;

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

  static const chooseEndpointsKey = Key('progress-private-photo-endpoints');
  static const enlargePairKey = Key('progress-private-photo-enlarge');
  static const albumKey = Key('progress-private-photo-album');
  static const viewerKey = Key('progress-private-photo-viewer');
  static const closeViewerKey = Key('progress-private-photo-close');
  static Key openPhotoKey(String id) =>
      ValueKey<String>('progress-private-open:$id');
  static const pairContainerKey = Key('progress-private-photo-pair');
  static const sideBySideLayoutKey = Key('progress-private-photo-side-by-side');
  static const verticalLayoutKey = Key('progress-private-photo-vertical');

  static Key choiceKey(String id) =>
      ValueKey<String>('progress-private-choice:$id');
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
  // Never retain a frame or image outside the existing revocable panel.
  Object? _enlargedFrame;
  Object? _fullIdentity;
  List<ProgressPhoto>? _swipeOrder;
  void _step(ProgressPhoto photo, int offset) {
    final ordered =
        _swipeOrder ?? widget.controller.state.choices.reversed.toList();
    final at = ordered.indexOf(photo);
    if (at < 0 || at + offset < 0 || at + offset >= ordered.length) return;
    unawaited(
      _openSingle(
        widget.controller,
        _trackedBindingIdentity,
        ordered[at + offset],
      ),
    );
  }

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
      _swipeOrder = null;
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
    _enlargedFrame = null;
    _fullIdentity = null;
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
      _swipeOrder = null;
      _firstSelectedId = null;
      _secondSelectedId = null;
      _evictAllOwnedProviders();
    } else if (state.single &&
        state.phase == ProgressPrivateMediaPhase.ready &&
        state.frames.length == 1) {
      _retainOnlyProvidersFor({state.frames.single.cacheIdentity});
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
    String? pairedSecondId,
  }) {
    if (!mounted || !identical(widget.controller, observed)) return;
    final (currentState, currentBinding) = _readController(observed);
    if (!identical(currentBinding, observedBinding)) return;
    if (!currentState.canLoad) return;

    final nextFirst = isFirst ? selectedId : _firstSelectedId;
    final nextSecond = isFirst
        ? pairedSecondId ?? _secondSelectedId
        : selectedId;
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
    observed.rejectSameDay(nextFirst, nextSecond);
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

  Future<void> _openSingle(
    ProgressPrivateMediaController observed,
    Object binding,
    ProgressPhoto photo,
  ) async {
    if (!mounted || !identical(widget.controller, observed)) return;
    final (initial, currentBinding) = _readController(observed);
    if (!identical(binding, currentBinding) || !initial.canViewSingle) return;
    final loaded = initial.frames
        .where(
          (frame) =>
              frame.photo.id == photo.id &&
              frame.photo.version == photo.version &&
              _ownedProviders.containsKey(frame.cacheIdentity),
        )
        .firstOrNull;
    if (loaded != null) {
      _showFrame(loaded);
      return;
    }
    if (!await observed.selectSingle(photo.id, photo.version)) return;
    if (!mounted || !identical(widget.controller, observed)) return;
    final (latest, latestBinding) = _readController(observed);
    if (!identical(binding, latestBinding) ||
        !latest.single ||
        latest.frames.length != 1) {
      return;
    }
    final frame = latest.frames.single;
    if (frame.photo.id != photo.id || frame.photo.version != photo.version) {
      return;
    }
    if (!TickerMode.valuesOf(context).enabled ||
        ModalRoute.of(context)?.isCurrent == false) {
      observed.dismissSingle(frame.cacheIdentity);
      return;
    }
    _showFrame(frame);
  }

  void _showFrame(ProgressMediaFrame frame) {
    if (!mounted ||
        !widget.controller.state.frames.contains(frame) ||
        frame.imageBytes == null) {
      return;
    }
    setState(() => _fullIdentity = frame.cacheIdentity);
  }

  void _closeFrame(Object identity) {
    if (!mounted || !identical(_fullIdentity, identity)) return;
    setState(() => _fullIdentity = null);
    widget.controller.dismissSingle(identity);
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
    final full =
        bindingDrifted || state.phase != ProgressPrivateMediaPhase.ready
        ? null
        : state.frames
              .where((f) => identical(_fullIdentity, f.cacheIdentity))
              .firstOrNull;
    final fullBytes = full?.imageBytes;
    final eligibleGallery =
        state.choices.isNotEmpty &&
        state.phase != ProgressPrivateMediaPhase.locked &&
        state.phase != ProgressPrivateMediaPhase.unavailable;

    return LayoutBuilder(
      builder: (context, constraints) {
        final content = Padding(
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Ảnh riêng tư',
                key: ProgressPrivatePhotoPanel.readOnlyNoticeKey,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              if (eligibleGallery) ...[
                _PhotoAlbum(
                  key: ValueKey((observed, binding)),
                  choices: state.choices,
                  media: observed,
                  onCompare: widget.onCompare == null
                      ? null
                      : () => widget.onCompare!(null),
                  viewerOpen: full != null,
                  message: state.phase == ProgressPrivateMediaPhase.failed
                      ? state.message
                      : null,
                  onOpen: state.canViewSingle
                      ? (photo, order) {
                          _swipeOrder = order;
                          unawaited(_openSingle(observed, binding, photo));
                        }
                      : null,
                ),
                const SizedBox(height: 12),
              ],
              if (!eligibleGallery ||
                  widget.onCompare == null ||
                  !state.hasPair ||
                  state.single &&
                      state.phase == ProgressPrivateMediaPhase.loading)
                _buildBody(
                  context,
                  observed: observed,
                  state: state,
                  binding: binding,
                  firstSelectedId: effectiveFirst,
                  secondSelectedId: effectiveSecond,
                ),
              if (widget.onCompare != null &&
                  state.phase == ProgressPrivateMediaPhase.failed &&
                  state.message != null)
                Text(state.message!),
              if (full != null &&
                  fullBytes != null &&
                  TickerMode.valuesOf(context).enabled)
                _FullPhoto(
                  key: ValueKey(full.cacheIdentity),
                  date:
                      deletionAlbumLabels(state.choices)[full.photo] ??
                      full.photo.date.displayDay,
                  onStep: (offset) => _step(full.photo, offset),
                  onCompare: widget.onCompare == null
                      ? null
                      : () {
                          if (!identical(_fullIdentity, full.cacheIdentity) ||
                              full.imageBytes == null) {
                            return;
                          }
                          _closeFrame(full.cacheIdentity);
                          widget.onCompare!(full.photo);
                        },
                  onDelete: widget.onDelete == null
                      ? null
                      : () {
                          if (!identical(_fullIdentity, full.cacheIdentity) ||
                              full.imageBytes == null) {
                            return;
                          }
                          _closeFrame(full.cacheIdentity);
                          widget.onDelete!(full.photo);
                        },
                  metric: observed.metricFor(full),
                  provider: _ownedProviders.putIfAbsent(
                    full.cacheIdentity,
                    () => MemoryImage(fullBytes),
                  ),
                  onClose: () => _closeFrame(full.cacheIdentity),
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
    if (state.single) {
      if (state.phase == ProgressPrivateMediaPhase.loading) {
        return const NouraEmptyState(
          isLoading: true,
          icon: Icons.hourglass_top_rounded,
          title: 'Đang mở ảnh',
          message: 'Vui lòng đợi trong giây lát.',
        );
      }
      if (state.phase == ProgressPrivateMediaPhase.failed && !state.hasPair) {
        return NouraInlineMessage(
          key: ProgressPrivatePhotoPanel.errorMessageKey,
          tone: NouraMessageTone.error,
          message: state.message ?? 'Chưa mở được ảnh.',
        );
      }
      if (state.phase == ProgressPrivateMediaPhase.ready) {
        return const SizedBox.shrink();
      }
    }
    return switch (state.phase) {
      ProgressPrivateMediaPhase.locked => const Text(
        'Đăng nhập để xem hai ảnh riêng tư khi tài khoản có quyền.',
        key: ProgressPrivatePhotoPanel.lockedKey,
      ),
      ProgressPrivateMediaPhase.unavailable => Text(
        state.message ?? 'Chưa kết nối nguồn ảnh riêng tư.',
        key: ProgressPrivatePhotoPanel.unavailableKey,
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
    final palette = AppColors.of(context);
    final countNote = state.choices.isEmpty
        ? 'Chưa có ảnh sẵn sàng trong khoảng này.'
        : '${state.choices.length} ảnh sẵn sàng · Cần hai ngày khác nhau.';
    return NouraSurface(
      key: ProgressPrivatePhotoPanel.emptyKey,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            backgroundColor: palette.lilac,
            foregroundColor: palette.onAccent,
            child: const Icon(Icons.photo_library_outlined),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(countNote, style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 4),
                const Text('Đổi khoảng ngày để tìm hai mốc ảnh.'),
              ],
            ),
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
    // M3 supplies ready photos in chronological order. A day with multiple
    // shots must be disambiguated by the user, even at an endpoint.
    final showEndpoints =
        choices.length >= 2 &&
        choices[0].date != choices[1].date &&
        choices.last.date != choices[choices.length - 2].date &&
        (validFirst != choices.first.id || validSecond != choices.last.id);
    final sameDay =
        validFirst != null &&
        validSecond != null &&
        choices.firstWhere((p) => p.id == validFirst).date ==
            choices.firstWhere((p) => p.id == validSecond).date;
    final isLoading = state.phase == ProgressPrivateMediaPhase.loading;
    final canTriggerLoad =
        state.canLoad && !sameDay && validFirst != null && validSecond != null;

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
                M61gInfoSection(
                  toggleKey: const Key('progress-photo-compare-help'),
                  tooltip: 'Mẹo so sánh ảnh',
                  summary: 'Chọn hai ngày khác nhau',
                  summaryStyle: textTheme.titleSmall?.copyWith(
                    color: AppColors.of(context).textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                  details:
                      'Chọn cùng góc chụp và ánh sáng. Ảnh cũ sẽ hiện trước.',
                ),
                if (showEndpoints && state.canLoad)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: TextButton.icon(
                      key: ProgressPrivatePhotoPanel.chooseEndpointsKey,
                      style: TextButton.styleFrom(
                        backgroundColor: AppColors.of(context).surfaceSelected,
                        minimumSize: const Size(0, 48),
                      ),
                      onPressed: () => _handleSelectionChanged(
                        observed: observed,
                        observedBinding: binding,
                        isFirst: true,
                        selectedId: choices.first.id,
                        pairedSecondId: choices.last.id,
                      ),
                      icon: const Icon(Icons.date_range_outlined),
                      label: Text(
                        'Chọn nhanh\n${choices.first.date.displayDay} – ${choices.last.date.displayDay}',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                const SizedBox(height: AppSpacing.md),

                LayoutBuilder(
                  builder: (context, size) {
                    final first = _PhotoChoiceField(
                      key: ProgressPrivatePhotoPanel.firstPhotoDropdownKey,
                      dropdownKey:
                          ValueKey<(ProgressPrivateMediaController, Object)>((
                            observed,
                            binding,
                          )),
                      label: 'Trước',
                      hint: 'Chọn ngày',
                      value: validFirst,
                      choices: choices,
                      enabled: state.canLoad,
                      onChanged: (value) => _handleSelectionChanged(
                        observed: observed,
                        observedBinding: binding,
                        isFirst: true,
                        selectedId: value,
                      ),
                    );
                    final second = _PhotoChoiceField(
                      key: ProgressPrivatePhotoPanel.secondPhotoDropdownKey,
                      dropdownKey:
                          ValueKey<(ProgressPrivateMediaController, Object)>((
                            observed,
                            binding,
                          )),
                      label: 'Sau',
                      hint: 'Chọn ngày',
                      value: validSecond,
                      choices: choices,
                      enabled: state.canLoad,
                      onChanged: (value) => _handleSelectionChanged(
                        observed: observed,
                        observedBinding: binding,
                        isFirst: false,
                        selectedId: value,
                      ),
                    );
                    if (size.maxWidth < 280 ||
                        MediaQuery.textScalerOf(context).scale(14) > 16) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [first, const SizedBox(height: 12), second],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(child: first),
                        const SizedBox(width: 10),
                        Expanded(child: second),
                      ],
                    );
                  },
                ),
                if (sameDay && state.phase != ProgressPrivateMediaPhase.failed)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'Hai mốc đang trùng ngày. Hãy đổi một mốc.',
                      style: textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                const SizedBox(height: AppSpacing.md),
                NouraPrimaryButton(
                  key: ProgressPrivatePhotoPanel.loadPairButtonKey,
                  label: state.phase == ProgressPrivateMediaPhase.failed
                      ? 'Tải lại cặp ảnh'
                      : 'So sánh ảnh',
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
                message: 'Ảnh cũ đã được ẩn.',
              ),
            ),
          ] else if (selectionDriftedFromLoaded) ...[
            const SizedBox(height: AppSpacing.md),
            const NouraInlineMessage(
              key: ProgressPrivatePhotoPanel.selectionChangedNoticeKey,
              tone: NouraMessageTone.information,
              message: 'Ảnh cũ đã được ẩn. Nhấn “So sánh ảnh” để xem cặp mới.',
            ),
          ] else if (displayPair != null) ...[
            const SizedBox(height: AppSpacing.md),
            _buildPhotoPairComparison(context, displayPair),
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
          final identity = pair[0].$1.cacheIdentity;
          final expanded = identical(identity, _enlargedFrame);
          final sideBySide =
              !expanded && constraints.maxWidth >= 316 && textScale <= 1.25;
          DateTime day(ProgressPhoto photo) =>
              DateTime.parse('${photo.date.value}T00:00:00Z');
          final days = day(
            pair[1].$1.photo,
          ).difference(day(pair[0].$1.photo)).inDays;

          final firstCard = _PrivatePhotoCard(
            key: ProgressPrivatePhotoPanel.photoCardKey(0),
            index: 0,
            slotLabel: 'Mốc trước',
            expanded: expanded,
            metric: widget.controller.metricFor(pair[0].$1),
            onOpen: () => _showFrame(pair[0].$1),
            frame: pair[0].$1,
            provider: pair[0].$2,
          );
          final secondCard = _PrivatePhotoCard(
            key: ProgressPrivatePhotoPanel.photoCardKey(1),
            index: 1,
            slotLabel: 'Mốc sau',
            expanded: expanded,
            metric: widget.controller.metricFor(pair[1].$1),
            onOpen: () => _showFrame(pair[1].$1),
            frame: pair[1].$1,
            provider: pair[1].$2,
          );

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Cách nhau $days ngày',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  TextButton.icon(
                    key: ProgressPrivatePhotoPanel.enlargePairKey,
                    style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                    onPressed: () {
                      if (!mounted || !_ownedProviders.containsKey(identity)) {
                        return;
                      }
                      setState(
                        () => _enlargedFrame = expanded ? null : identity,
                      );
                    },
                    icon: Icon(
                      expanded
                          ? Icons.zoom_in_map_rounded
                          : Icons.zoom_out_map_rounded,
                    ),
                    label: Text(expanded ? 'Thu gọn' : 'Xem lớn'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (sideBySide)
                Row(
                  key: ProgressPrivatePhotoPanel.sideBySideLayoutKey,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: firstCard),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(child: secondCard),
                  ],
                )
              else
                Column(
                  key: ProgressPrivatePhotoPanel.verticalLayoutKey,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    firstCard,
                    const SizedBox(height: AppSpacing.md),
                    secondCard,
                  ],
                ),
              const SizedBox(height: 10),
              Text(
                'NOURA không ước tính số đo từ ảnh.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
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

  String _label(ProgressPhoto photo) {
    final onDay = choices.where((p) => p.date == photo.date).toList();
    if (onDay.length == 1) return photo.date.displayDay;
    final ordinal = onDay.indexWhere((p) => p.id == photo.id) + 1;
    return '${photo.date.displayDay} · Ảnh $ordinal';
  }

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
          floatingLabelBehavior: FloatingLabelBehavior.always,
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
                  color: enabled
                      ? AppColors.of(context).textSecondary
                      : AppColors.of(context).textDisabled,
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
                        _label(photo),
                        key: ProgressPrivatePhotoPanel.choiceKey(photo.id),
                        overflow: TextOverflow.ellipsis,
                        maxLines: 2,
                        style: textTheme.bodyMedium?.copyWith(
                          color: AppColors.of(context).textPrimary,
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
    required this.expanded,
    required this.metric,
    required this.onOpen,
    super.key,
  });

  final int index;
  final String slotLabel;
  final ProgressMediaFrame frame;
  final MemoryImage provider;
  final bool expanded;
  final ProgressDailyMetric? metric;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final photoDate = frame.photo.date.displayDay;
    final imageSemanticLabel = 'Ảnh tiến trình $slotLabel ngày $photoDate';

    return NouraSurface(
      padding: const EdgeInsets.all(AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              color: index == 0
                  ? AppColors.of(context).lilac
                  : AppColors.of(context).mint,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Text(
                '$slotLabel · $photoDate',
                key: ProgressPrivatePhotoPanel.photoDateLabelKey(index),
                textAlign: TextAlign.center,
                style: textTheme.labelLarge?.copyWith(
                  color: AppColors.of(context).onAccent,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Container(
            constraints: const BoxConstraints(minHeight: 220),
            width: double.infinity,
            decoration: BoxDecoration(
              color: AppColors.of(context).background,
              borderRadius: BorderRadius.circular(AppRadii.control),
              border: Border.all(color: AppColors.of(context).divider),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onOpen,
              child: Image(
                height: expanded ? 420 : 220,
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
                        Icon(
                          Icons.broken_image_outlined,
                          color: AppColors.of(context).textSecondary,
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
          ),
          if (metric != null) ...[
            const SizedBox(height: 6),
            Text(_metricLabel(metric!), style: textTheme.bodyMedium),
          ],
          TextButton.icon(
            onPressed: onOpen,
            icon: const Icon(Icons.fullscreen_rounded),
            label: const Text('Toàn màn hình'),
          ),
        ],
      ),
    );
  }
}

String _metricLabel(ProgressDailyMetric row) => [
  if (row.weight case final value?) '${value.decimal.replaceAll('.', ',')} kg',
  if (row.waist case final value?)
    'Eo ${value.decimal.replaceAll('.', ',')} cm',
].join(' · ');

class _PhotoAlbum extends StatefulWidget {
  const _PhotoAlbum({
    required this.choices,
    required this.onOpen,
    required this.media,
    required this.viewerOpen,
    required this.onCompare,
    required this.message,
    super.key,
  });
  final List<ProgressPhoto> choices;
  final ProgressPrivateMediaController media;
  final bool viewerOpen;
  final String? message;
  final VoidCallback? onCompare;
  final void Function(ProgressPhoto, List<ProgressPhoto>)? onOpen;
  @override
  State<_PhotoAlbum> createState() => _PhotoAlbumState();
}

class _PhotoAlbumState extends State<_PhotoAlbum> {
  bool _all = false, _visible = false;
  void _close() {
    if (mounted && !widget.viewerOpen) setState(() => _all = false);
  }

  @override
  Widget build(BuildContext context) {
    final labels = deletionAlbumLabels(widget.choices);
    final ordered = widget.choices.reversed.toList(growable: false);
    final recent = ordered.take(6).toList();
    return NouraSurface(
      key: ProgressPrivatePhotoPanel.albumKey,
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              TextButton.icon(
                key: const Key('progress-show-thumbnails'),
                icon: Icon(
                  _visible
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                ),
                label: Text(_visible ? 'Ẩn ảnh' : 'Hiện ảnh'),
                onPressed: () => setState(() => _visible = !_visible),
              ),
              TextButton(
                key: const Key('progress-open-gallery'),
                onPressed: () => setState(() => _all = true),
                child: Text('Xem tất cả (${ordered.length})'),
              ),
            ],
          ),
          LayoutBuilder(
            builder: (_, box) {
              final columns =
                  box.maxWidth < 215 ||
                      MediaQuery.textScalerOf(context).scale(12) > 17
                  ? 2
                  : 3;
              final width = (box.maxWidth - 6 * (columns - 1)) / columns;
              return Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final photo in recent)
                    SizedBox(
                      width: width,
                      height: (width * 1.18).clamp(96.0, 162.0),
                      child: ProgressPhotoTile(
                        key: ProgressPrivatePhotoPanel.openPhotoKey(photo.id),
                        photo: photo,
                        label: labels[photo]!,
                        media: _visible ? widget.media : null,
                        onTap: widget.onOpen == null
                            ? null
                            : () => widget.onOpen!(photo, ordered),
                      ),
                    ),
                ],
              );
            },
          ),
          if (widget.onCompare != null)
            OutlinedButton.icon(
              key: const Key('progress-pick-comparison'),
              onPressed: widget.onCompare,
              icon: const Icon(Icons.compare_rounded),
              label: const Text('Chọn ảnh để so sánh'),
            ),
          if (_all && TickerMode.valuesOf(context).enabled)
            ProgressPhotoLayer(
              onClose: _close,
              body: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Thư viện ảnh riêng tư',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Đóng thư viện',
                          onPressed: _close,
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                    if (widget.onOpen == null) const LinearProgressIndicator(),
                    if (widget.message != null) Text(widget.message!),
                    Expanded(
                      child: ProgressPhotoGrid(
                        photos: widget.choices,
                        media: widget.media,
                        onPick: widget.onOpen,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// This overlay is part of the revocable panel, never a retained image route.
/// Replacing its binding, losing the frame or leaving the tab removes it.
class _FullPhoto extends StatefulWidget {
  const _FullPhoto({
    required this.date,
    required this.metric,
    required this.provider,
    required this.onClose,
    required this.onStep,
    this.onDelete,
    this.onCompare,
    super.key,
  });
  final String date;
  final ProgressDailyMetric? metric;
  final MemoryImage provider;
  final VoidCallback onClose;
  final ValueChanged<int> onStep;
  final VoidCallback? onDelete, onCompare;
  @override
  State<_FullPhoto> createState() => _FullPhotoState();
}

class _FullPhotoState extends State<_FullPhoto> {
  final _overlay = OverlayPortalController()..show();
  final _zoom = TransformationController();
  Offset? _start;
  bool _deleting = false;
  @override
  void dispose() {
    _zoom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: false,
    onPopInvokedWithResult: (popped, _) {
      if (!popped && mounted) widget.onClose();
    },
    child: OverlayPortal(
      controller: _overlay,
      overlayLocation: OverlayChildLocation.rootOverlay,
      overlayChildBuilder: (context) => BlockSemantics(
        child: Material(
          key: ProgressPrivatePhotoPanel.viewerKey,
          color: const Color(0xff0d2228),
          child: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.lock_outline_rounded,
                        color: Color(0xffb9e5c8),
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          widget.date,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                            fontSize: 17,
                          ),
                        ),
                      ),
                      IconButton(
                        key: ProgressPrivatePhotoPanel.closeViewerKey,
                        tooltip: 'Đóng ảnh',
                        onPressed: widget.onClose,
                        icon: const Icon(
                          Icons.close_rounded,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: InteractiveViewer(
                    maxScale: 4,
                    transformationController: _zoom,
                    onInteractionStart: (details) =>
                        _start = details.localFocalPoint,
                    onInteractionUpdate: (details) {
                      final initial = _start;
                      if (initial == null ||
                          details.pointerCount != 1 ||
                          _zoom.value.getMaxScaleOnAxis() > 1.01) {
                        _start = null;
                        return;
                      }
                      final delta = details.localFocalPoint - initial;
                      if (delta.dx.abs() > 62 &&
                          delta.dx.abs() > delta.dy.abs() * 1.5) {
                        _start = null;
                        widget.onStep(delta.dx < 0 ? 1 : -1);
                      }
                    },
                    child: Image(
                      image: widget.provider,
                      fit: BoxFit.contain,
                      gaplessPlayback: false,
                      semanticLabel: 'Ảnh tiến trình ngày ${widget.date}',
                      errorBuilder: (_, error, stack) => const Center(
                        child: Text(
                          'Không thể hiển thị ảnh này.',
                          style: TextStyle(color: Colors.white),
                        ),
                      ),
                    ),
                  ),
                ),
                if (_deleting) ...[
                  Text(
                    'Xóa ảnh ngày ${widget.date} khỏi NOURA? Ảnh gốc trên máy vẫn được giữ.',
                    style: const TextStyle(color: Colors.white),
                    textAlign: TextAlign.center,
                  ),
                  Wrap(
                    alignment: WrapAlignment.center,
                    children: [
                      TextButton(
                        onPressed: () => setState(() => _deleting = false),
                        child: const Text(
                          'Hủy',
                          style: TextStyle(color: Colors.white),
                        ),
                      ),
                      FilledButton(
                        onPressed: widget.onDelete,
                        child: const Text('Xác nhận xóa ảnh'),
                      ),
                    ],
                  ),
                ] else if (widget.onCompare != null || widget.onDelete != null)
                  Row(
                    children: [
                      if (widget.onCompare != null)
                        Expanded(
                          child: TextButton.icon(
                            style: TextButton.styleFrom(
                              foregroundColor: Colors.white,
                            ),
                            onPressed: widget.onCompare,
                            icon: const Icon(Icons.compare),
                            label: const Text('Chọn làm mốc'),
                          ),
                        ),
                      if (widget.onDelete != null)
                        IconButton(
                          key: const Key('progress-viewer-delete'),
                          tooltip: 'Xóa ảnh',
                          onPressed: () => setState(() => _deleting = true),
                          icon: const Icon(
                            Icons.delete_outline,
                            color: Colors.white,
                          ),
                        ),
                    ],
                  ),
                if (widget.metric case final metric?)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      _metricLabel(metric),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                        fontSize: 16,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      child: const SizedBox.shrink(),
    ),
  );
}
