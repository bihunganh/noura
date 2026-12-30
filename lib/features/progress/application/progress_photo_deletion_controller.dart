import 'package:flutter/foundation.dart';

import '../data/progress_photo_delete_runtime.dart';
import '../domain/progress.dart';
import 'progress_controller.dart';
import 'progress_media_host_binding.dart';
import 'progress_photo_deletion.dart';
import 'progress_private_media_controller.dart';
import 'progress_runtime_policy.dart';

abstract interface class ProgressPhotoDeletionPort {
  String get backend;
  bool get isEnabled;
  Future<ProgressPhotoDeleteIntent?> pendingIntent(ProgressSessionScope scope);
  Future<ProgressPhotoDeleteResult> submit(
    ProgressSessionScope scope,
    ProgressPhoto photo,
  );
  Future<ProgressPhotoDeleteResult?> reconcile(ProgressSessionScope scope);
}

final class SdkProgressPhotoDeletionPort implements ProgressPhotoDeletionPort {
  SdkProgressPhotoDeletionPort({required this.runtime, required this.backend});
  final ProgressPhotoDeleteRuntime runtime;
  @override
  final String backend;
  @override
  bool get isEnabled => runtime.isEnabled;
  @override
  Future<ProgressPhotoDeleteIntent?> pendingIntent(ProgressSessionScope s) =>
      runtime.pendingIntent(s);
  @override
  Future<ProgressPhotoDeleteResult> submit(
    ProgressSessionScope s,
    ProgressPhoto p,
  ) => runtime.submitConfirmed(s, userConfirmed: true, photo: p);
  @override
  Future<ProgressPhotoDeleteResult?> reconcile(ProgressSessionScope s) =>
      runtime.reconcile(s, userConfirmed: true);
}

enum ProgressPhotoDeletionPhase {
  locked,
  needsCheck,
  idle,
  selected,
  pending,
  deleted,
  failed,
}

final class ProgressPhotoDeletionState {
  ProgressPhotoDeletionState({
    required this.phase,
    required this.isBusy,
    this.selected,
    this.pending,
    this.message,
    List<ProgressPhoto> choices = const [],
    Set<String> hiddenPhotoIds = const {},
  }) : choices = List.unmodifiable(choices),
       hiddenPhotoIds = Set.unmodifiable(hiddenPhotoIds);
  final ProgressPhotoDeletionPhase phase;
  final bool isBusy;
  final ProgressPhoto? selected;
  final ProgressPhotoDeleteIntent? pending;
  final String? message;
  final List<ProgressPhoto> choices;
  final Set<String> hiddenPhotoIds;
}

/// Caller owns SDK, Progress and media lifecycles. No automatic DB/network
/// action. While enabled, private media is locked until explicit local pending
/// inspection. Quarantined IDs stay hidden across stale reloads in this owner.
final class ProgressPhotoDeletionController extends ChangeNotifier {
  ProgressPhotoDeletionController({
    this.policy = const ProgressRuntimePolicy.closed(),
    required this.progress,
    required this.media,
    required this.bindings,
    required this.port,
    required this.currentScope,
  }) : _testOnly = false {
    _attach();
  }
  ProgressPhotoDeletionController.forTesting({
    required this.progress,
    required this.media,
    required this.bindings,
    required ProgressPhotoDeletionPort this.port,
    required this.currentScope,
  }) : policy = const ProgressRuntimePolicy.closed(),
       _testOnly = true {
    progressPhotoDeleteOrigin(port!.backend, loopbackOnly: true);
    _attach();
  }
  final ProgressController progress;
  final ProgressPrivateMediaController media;
  final ProgressMediaSnapshotBindings bindings;
  final ProgressPhotoDeletionPort? port;
  final ProgressSessionScope? Function() currentScope;
  final ProgressRuntimePolicy policy;
  final bool _testOnly;
  final _hidden = <String, Set<String>>{};
  ProgressSessionScope? _bound;
  ProgressSnapshot? _snapshot;
  ProgressLocalPreview? _draft;
  ProgressDraftPhase? _draftPhase;
  String? _phaseId;
  int? _phaseVersion;
  Object? _op;
  Object _bindingIdentity = Object();
  var _formEpoch = 0;
  bool _known = false, _disposed = false, _filtering = false;
  ProgressPhoto? _selected;
  ProgressPhotoDeleteIntent? _pending;
  ProgressPhotoDeletionPhase _phase = ProgressPhotoDeletionPhase.locked;
  String? _message;
  late ProgressPhotoDeletionState _state;
  void _attach() {
    progress.addListener(refreshBinding);
    media.addListener(_mediaChanged);
    refreshBinding();
  }

  String get writeGateLabel => progress.state.writeGateLabel;
  bool get isEnabled =>
      !_disposed &&
      (policy.allowsWritesTo(port?.backend ?? '') || _testOnly) &&
      (port?.isEnabled ?? false);
  ProgressPhotoDeletionState get state => _state;
  Object get bindingIdentity => _bindingIdentity;
  ProgressSessionScope? _scope() {
    try {
      return currentScope();
    } catch (_) {
      return null;
    }
  }

  bool _trusted(ProgressSessionScope? s) {
    try {
      final p = progress.state;
      return s != null &&
          policy.allowsMutationOwner(s.ownerId) &&
          s.isCurrent() &&
          identical(s, _scope()) &&
          {
            ProgressViewPhase.ready,
            ProgressViewPhase.empty,
          }.contains(p.phase) &&
          p.snapshot != null &&
          p.snapshot!.ownerId == s.ownerId &&
          bindings.matches(p.snapshot!, s);
    } catch (_) {
      return false;
    }
  }

  Set<String> get _bans =>
      _bound == null ? const {} : _hidden[_bound!.ownerId] ?? const {};
  bool _validPhoto(ProgressPhoto p) {
    try {
      if (p.ownerId != _bound?.ownerId ||
          p.version > 2147483645 ||
          {
            ProgressPhotoState.deletePending,
            ProgressPhotoState.deleted,
          }.contains(p.state)) {
        return false;
      }
      ProgressPhotoDeleteIntent(
        backend: port!.backend,
        ownerId: p.ownerId,
        photoId: p.id,
        expectedVersion: p.version,
        commandId: p.id,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  List<ProgressPhoto> get _choices => !_trusted(_bound) || !_known
      ? const []
      : progress.state.snapshot!.photos
            .where((p) => _validPhoto(p) && !_bans.contains(p.id))
            .toList();
  bool get canCheck => isEnabled && _trusted(_bound) && _op == null;
  bool get canSelect =>
      canCheck &&
      _known &&
      _pending == null &&
      _phase != ProgressPhotoDeletionPhase.pending;
  bool get canConfirm =>
      canSelect &&
      _selected != null &&
      _choices.any((p) => identical(p, _selected)) &&
      (!policy.privatePhotosOnly ||
          _selected!.state != ProgressPhotoState.ready ||
          media.state.choices.any(
            (p) =>
                p.id == _selected!.id &&
                p.version == _selected!.version &&
                p.date == _selected!.date &&
                p.ownerId == _selected!.ownerId,
          ));
  bool get canReconcile =>
      canCheck &&
      (_pending != null || _phase == ProgressPhotoDeletionPhase.pending);
  void _publish() {
    _state = ProgressPhotoDeletionState(
      phase: !isEnabled || !_trusted(_bound)
          ? ProgressPhotoDeletionPhase.locked
          : _phase,
      isBusy: _op != null,
      selected: _selected,
      pending: _pending,
      message: _message,
      choices: _choices,
      hiddenPhotoIds: _bans,
    );
    if (!_disposed) notifyListeners();
  }

  void refreshBinding() {
    if (_disposed) return;
    final s = _scope(), p = progress.state;
    if (!identical(s, _bound)) {
      _bindingIdentity = Object();
      _bound = s;
      _op = null;
      _known = false;
      _pending = null;
      _selected = null;
      _message = null;
      _formEpoch++;
      _phase = ProgressPhotoDeletionPhase.needsCheck;
    } else if (!identical(_snapshot, p.snapshot) ||
        !identical(_draft, p.preview) ||
        _draftPhase != p.draftPhase ||
        _phaseId != p.selectedPhaseId ||
        _phaseVersion != p.selectedPhaseVersion) {
      _bindingIdentity = Object();
      _formEpoch++;
      _selected = null;
      _message = null;
      _phase = _pending != null
          ? ProgressPhotoDeletionPhase.pending
          : _known
          ? ProgressPhotoDeletionPhase.idle
          : ProgressPhotoDeletionPhase.needsCheck;
    }
    _snapshot = p.snapshot;
    _draft = p.preview;
    _draftPhase = p.draftPhase;
    _phaseId = p.selectedPhaseId;
    _phaseVersion = p.selectedPhaseVersion;
    _filterMedia();
    _publish();
  }

  void _mediaChanged() {
    if (!_disposed && !_filtering) _filterMedia();
  }

  void _filterMedia() {
    // Closing the write runtime must not undo an already established local
    // privacy quarantine. A never-enabled read-only binding remains untouched.
    if (_filtering || (!isEnabled && _bans.isEmpty)) return;
    _filtering = true;
    try {
      final s = _bound, base = progress.state.snapshot;
      if (!_known || !_trusted(s) || base == null) {
        if (base != null) {
          progress.revokePhotoSelection(base.photos.map((p) => p.id).toSet());
        }
        if (media.state.phase != ProgressPrivateMediaPhase.locked) {
          media.bind(null, null);
        }
        return;
      }
      if (s != null) progress.quarantinePhotos(s, _bans);
      progress.revokePhotoSelection(_bans);
      final photos = base.photos.where((p) => !_bans.contains(p.id)).toList();
      final expected = photos
          .where((p) => p.state == ProgressPhotoState.ready)
          .map((p) => '${p.id}/${p.version}')
          .toSet();
      final current = media.state;
      final actual = current.choices.map((p) => '${p.id}/${p.version}').toSet();
      if (current.phase == ProgressPrivateMediaPhase.locked ||
          expected.length != actual.length ||
          !expected.containsAll(actual) ||
          current.frames.any((f) => _bans.contains(f.photo.id))) {
        media.bind(
          s,
          ProgressSnapshot(
            ownerId: base.ownerId,
            range: base.range,
            revision: base.revision,
            phases: base.phases,
            metrics: base.metrics,
            photos: photos,
          ),
        );
      }
    } finally {
      _filtering = false;
    }
  }

  void _hide(String owner, String id) {
    _hidden.putIfAbsent(owner, () => {}).add(id);
    _filterMedia();
  }

  bool selectPhoto(String id, int version) {
    if (!canSelect) return false;
    final found = _choices.where((p) => p.id == id && p.version == version);
    if (found.length != 1) return false;
    _formEpoch++;
    _selected = found.single;
    _phase = ProgressPhotoDeletionPhase.selected;
    _message = null;
    _publish();
    return true;
  }

  void cancelSelection() {
    if (!canCheck || _selected == null) return;
    _formEpoch++;
    _selected = null;
    _phase = ProgressPhotoDeletionPhase.idle;
    _message = null;
    _publish();
  }

  bool _owns(Object op, ProgressSessionScope s) {
    try {
      return !_disposed &&
          identical(_op, op) &&
          identical(_bound, s) &&
          identical(_scope(), s) &&
          s.isCurrent();
    } catch (_) {
      return false;
    }
  }

  void _identity(ProgressPhotoDeleteIntent i, ProgressSessionScope s) {
    if (i.backend != port!.backend || i.ownerId != s.ownerId) {
      throw const ProgressPhotoDeleteFailure();
    }
  }

  Future<void> inspectPending() async {
    if (!canCheck) return;
    final s = _bound!, op = Object(), epoch = _formEpoch;
    _op = op;
    _message = null;
    _publish();
    try {
      final i = await port!.pendingIntent(s);
      if (!_owns(op, s)) return;
      if (i != null) {
        _identity(i, s);
        _hide(s.ownerId, i.photoId);
      }
      _pending = i;
      _known = true;
      _selected = null;
      _phase = i == null
          ? ProgressPhotoDeletionPhase.idle
          : ProgressPhotoDeletionPhase.pending;
      _message = i == null ? null : 'Có yêu cầu xóa ảnh đang chờ đối soát.';
    } catch (_) {
      if (_owns(op, s)) {
        _known = false;
        _phase = ProgressPhotoDeletionPhase.failed;
        _message = 'Chưa đọc được yêu cầu xóa đang chờ. Hãy kiểm tra lại.';
      }
    } finally {
      if (_owns(op, s)) {
        _op = null;
        if (epoch != _formEpoch) {
          _selected = null;
          _message = null;
        }
        _filterMedia();
        _publish();
      }
    }
  }

  Future<void> confirm({required bool userConfirmed}) async {
    if (!userConfirmed || !canConfirm) return;
    final s = _bound!, photo = _selected!, op = Object(), epoch = _formEpoch;
    _op = op;
    _message = null;
    _hide(s.ownerId, photo.id);
    _publish();
    try {
      final r = await port!.submit(s, photo);
      if (!_owns(op, s)) return;
      _identity(r.intent, s);
      if (r.intent.photoId != photo.id ||
          r.intent.expectedVersion != photo.version) {
        throw const ProgressPhotoDeleteFailure();
      }
      _result(r, epoch, s);
    } catch (_) {
      if (_owns(op, s)) {
        _phase = ProgressPhotoDeletionPhase.pending;
        _message =
            'Ảnh đã tạm ẩn trên máy. Chưa xác minh thu hồi truy cập hoặc mục '
            'lưu trữ đã vắng mặt; yêu cầu vẫn chờ và giữ suất ảnh. Chỉ đối '
            'soát yêu cầu cũ.';
      }
    } finally {
      if (_owns(op, s)) {
        _op = null;
        _selected = null;
        if (epoch != _formEpoch) {
          _known = false;
          _pending = null;
          _phase = ProgressPhotoDeletionPhase.needsCheck;
          _message = null;
        }
        _filterMedia();
        _publish();
      }
    }
  }

  Future<void> reconcile({required bool userConfirmed}) async {
    if (!userConfirmed || !canReconcile) return;
    final s = _bound!, op = Object(), epoch = _formEpoch, original = _pending;
    _op = op;
    _message = null;
    _publish();
    try {
      final r = await port!.reconcile(s);
      if (!_owns(op, s)) return;
      if (r == null) {
        _phase = ProgressPhotoDeletionPhase.pending;
        _message =
            'Chưa có kết quả xác minh. Yêu cầu vẫn chờ và giữ suất ảnh; '
            'không gửi yêu cầu mới.';
      } else {
        _identity(r.intent, s);
        if (original != null && !r.intent.sameAs(original)) {
          throw const ProgressPhotoDeleteFailure();
        }
        _hide(s.ownerId, r.intent.photoId);
        _result(r, epoch, s);
      }
    } catch (_) {
      if (_owns(op, s)) {
        _phase = ProgressPhotoDeletionPhase.pending;
        _message =
            'Chưa xác minh mục lưu trữ đã vắng mặt. Giữ yêu cầu và suất '
            'ảnh để đối soát.';
      }
    } finally {
      if (_owns(op, s)) {
        _op = null;
        if (epoch != _formEpoch) {
          _known = false;
          _pending = null;
          _phase = ProgressPhotoDeletionPhase.needsCheck;
          _message = null;
        }
        _filterMedia();
        _publish();
      }
    }
  }

  void _result(
    ProgressPhotoDeleteResult r,
    int epoch,
    ProgressSessionScope scope,
  ) {
    _pending = r.outcome == ProgressPhotoDeleteOutcome.deleted
        ? null
        : r.intent;
    if (r.completes(r.intent)) {
      progress.noteVerifiedPhotoRemoval(scope, r.intent.photoId);
    }
    if (epoch != _formEpoch) return;
    _phase = r.outcome == ProgressPhotoDeleteOutcome.deleted
        ? ProgressPhotoDeletionPhase.deleted
        : ProgressPhotoDeletionPhase.pending;
    _message = r.outcome == ProgressPhotoDeleteOutcome.deleted
        ? 'Đã xác minh mục lưu trữ của ảnh không còn và quyền truy cập '
              'đã được thu hồi.'
        : 'Yêu cầu xóa vẫn chờ; chưa xác nhận mục lưu trữ đã vắng mặt. '
              'Suất ảnh vẫn được giữ.';
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _op = null;
    progress.removeListener(refreshBinding);
    media.removeListener(_mediaChanged);
    super.dispose();
  }
}
