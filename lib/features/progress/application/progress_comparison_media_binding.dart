import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/progress.dart';
import 'progress_controller.dart';
import 'progress_host_providers.dart';
import 'progress_media_host_binding.dart';
import 'progress_media_providers.dart';
import 'progress_private_media_controller.dart';

/// Selection synchronization only. Never requests images, grants or persistence.
/// Successful explicit image selection commits the same exact comparison dates.
/// A different metric comparison revokes old images, without automatically
/// selecting/fetching replacements. A failed image attempt leaves the previous
/// completed comparison intact; it does not invent a successful new selection.
final class ProgressComparisonMediaBinding {
  ProgressComparisonMediaBinding({
    required this.progress,
    required this.media,
    required this.bindings,
    required this.currentScope,
  }) {
    progress.addListener(_progressChanged);
    media.addListener(_mediaChanged);
    _progressChanged();
  }
  final ProgressController progress;
  final ProgressPrivateMediaController media;
  final ProgressMediaSnapshotBindings bindings;
  final ProgressSessionScope? Function() currentScope;
  bool _disposed = false, _syncing = false;
  ProgressViewState? _selectionStart;
  Object? _selectionBinding;

  ({ProgressSessionScope scope, ProgressSnapshot snapshot})? _context() {
    try {
      final state = progress.state,
          scope = currentScope(),
          snapshot = state.snapshot;
      if (scope == null ||
          !scope.isCurrent() ||
          snapshot == null ||
          !{
            ProgressViewPhase.ready,
            ProgressViewPhase.empty,
          }.contains(state.phase) ||
          snapshot.ownerId != scope.ownerId ||
          snapshot.range.key != state.range.key ||
          !bindings.matches(snapshot, scope) ||
          !identical(progress.state, state)) {
        return null;
      }
      return (scope: scope, snapshot: snapshot);
    } catch (_) {
      return null;
    }
  }

  void _mediaChanged() {
    if (_disposed || _syncing) return;
    final state = media.state;
    if (state.phase == ProgressPrivateMediaPhase.loading) {
      _selectionStart = progress.state;
      _selectionBinding = media.bindingIdentity;
      // An image completion must never discard a form/server confirmation.
      if (_selectionStart!.preview != null) {
        final context = _context();
        _selectionStart = null;
        _syncing = true;
        try {
          media.bind(context?.scope, context?.snapshot);
        } finally {
          _syncing = false;
        }
      }
      return;
    }
    if (state.phase != ProgressPrivateMediaPhase.ready ||
        state.frames.length != 2) {
      _selectionStart = null;
      return;
    }
    final started = _selectionStart;
    _selectionStart = null;
    final context = _context();
    _syncing = true;
    try {
      if (context == null) {
        _selectionStart = null;
        media.bind(null, null);
        return;
      }
      if (started == null ||
          !identical(progress.state, started) ||
          !identical(media.bindingIdentity, _selectionBinding)) {
        media.bind(context.scope, context.snapshot);
        return;
      }
      final a = state.frames[0], b = state.frames[1];
      final chosen = progressPhotoPair(
        snapshot: context.snapshot,
        firstDate: a.photo.date,
        secondDate: b.photo.date,
        firstId: a.photo.id,
        secondId: b.photo.id,
      );
      if (chosen.length != 2 ||
          a.photo.ownerId != context.scope.ownerId ||
          b.photo.ownerId != context.scope.ownerId ||
          a.photo.version != chosen[0].version ||
          b.photo.version != chosen[1].version ||
          a.imageBytes == null ||
          b.imageBytes == null) {
        media.bind(context.scope, context.snapshot);
        return;
      }
      if (!_matches(chosen)) {
        final updated = progress.compareDates(
          a.photo.date,
          b.photo.date,
          firstPhotoId: a.photo.id,
          secondPhotoId: b.photo.id,
        );
        if (!updated && identical(_context()?.snapshot, context.snapshot)) {
          media.bind(context.scope, context.snapshot);
        }
      }
    } finally {
      _syncing = false;
    }
  }

  bool _matches(List<ProgressPhoto> pair) {
    final state = progress.state, comparison = state.comparison;
    return comparison != null &&
        pair.length == 2 &&
        comparison.start == pair[0].date &&
        comparison.end == pair[1].date &&
        state.photoPair.length == 2 &&
        List.generate(
          2,
          (i) =>
              state.photoPair[i].id == pair[i].id &&
              state.photoPair[i].version == pair[i].version,
        ).every((same) => same);
  }

  void _progressChanged() {
    if (_disposed || _syncing) return;
    final phase = media.state.phase;
    if (phase != ProgressPrivateMediaPhase.ready &&
        phase != ProgressPrivateMediaPhase.loading) {
      return;
    }
    final context = _context(), frames = media.state.frames;
    _syncing = true;
    try {
      if (context == null) {
        _selectionStart = null;
        media.bind(null, null);
        return;
      }
      if (phase == ProgressPrivateMediaPhase.loading) {
        if (_selectionStart != null &&
            !identical(progress.state, _selectionStart)) {
          _selectionStart = null;
          media.bind(context.scope, context.snapshot);
        }
        return;
      }
      if (frames.length != 2 ||
          !_matches(frames.map((f) => f.photo).toList())) {
        media.bind(context.scope, context.snapshot);
      }
    } finally {
      _syncing = false;
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    progress.removeListener(_progressChanged);
    media.removeListener(_mediaChanged);
  }
}

final progressComparisonMediaBindingProvider =
    Provider.autoDispose<ProgressComparisonMediaBinding>((ref) {
      ref.watch(progressHostBindingProvider);
      ref.watch(progressMediaHostBindingProvider);
      final binding = ProgressComparisonMediaBinding(
        progress: ref.watch(progressControllerProvider),
        media: ref.watch(progressPrivateMediaControllerProvider),
        bindings: ref.watch(progressMediaSnapshotBindingsProvider),
        currentScope: () => ref.read(progressHostSessionSourceProvider)?.scope,
      );
      ref.onDispose(binding.dispose);
      return binding;
    });
