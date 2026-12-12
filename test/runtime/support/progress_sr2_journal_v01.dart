import 'dart:convert';
import 'dart:io';

/// Only synthetic local admin evidence can be consumed by this OFFLINE build.
/// A real admin/credential activation entry is deliberately absent, not a flag.
final class Sr2SyntheticAdminProof {
  Sr2SyntheticAdminProof({
    required this.namespace,
    required this.owners,
    this.rows = 34,
    this.healthy = true,
    this.schemaUnchanged = true,
  });
  final Object namespace, owners;
  final int rows;
  final bool healthy, schemaUnchanged;
}

final class Sr2JournalFailure implements Exception {
  const Sr2JournalFailure();
  @override
  String toString() => 'SR2 offline evidence stopped; preserve journal.';
}

void _need(bool ok) {
  if (!ok) throw const Sr2JournalFailure();
}

final class Sr2SdkJournal {
  Sr2SdkJournal._(this.root, this.namespace, this.owners);
  final Directory root;
  final Object namespace, owners;
  final _states = <String, String>{};
  String? _active;
  int _seq = 0, _cursor = 0;
  bool _broken = false, _failed = false, _finished = false;
  static String sdkId(int i) => 'SRQ${i.toString().padLeft(2, '0')}';
  static List<String> get ordered => [
    'PROJECT_PRE',
    'EXACT34_PRE',
    for (var i = 1; i <= 18; i++) sdkId(i),
    'EXACT34_POST',
    'PROJECT_POST',
  ];
  static Sr2SdkJournal create(
    Directory parent,
    Uri endpoint,
    Object namespace,
    Object owners,
  ) {
    _need(
      endpoint.scheme == 'http' &&
          {'127.0.0.1', '::1'}.contains(endpoint.host) &&
          endpoint.userInfo.isEmpty &&
          !endpoint.hasQuery &&
          !endpoint.hasFragment &&
          (endpoint.path.isEmpty || endpoint.path == '/'),
    );
    final base = parent.resolveSymbolicLinksSync();
    final temp = Directory.systemTemp.resolveSymbolicLinksSync();
    final name = base.split(Platform.pathSeparator).last;
    _need(
      FileSystemEntity.parentOf(base) == temp &&
          name.startsWith('noura-sr2-sdk-'),
    );
    final root = Directory('$base/claimed');
    _need(
      FileSystemEntity.typeSync(root.path, followLinks: false) ==
          FileSystemEntityType.notFound,
    );
    root.createSync();
    final claim = File('${root.path}/claim.json');
    claim.createSync(exclusive: true);
    final out = claim.openSync(mode: FileMode.writeOnly);
    try {
      out.writeStringSync(
        jsonEncode({
          'kind': 'SYNTHETIC_SDK_SR2_CONSUMED_NOT_LIVE',
          'pid': pid,
          'live_permitted': false,
          'endpoint': endpoint.toString(),
        }),
      );
      out.flushSync();
    } finally {
      out.closeSync();
    }
    return Sr2SdkJournal._(
      root,
      jsonDecode(jsonEncode(namespace)) as Object,
      jsonDecode(jsonEncode(owners)) as Object,
    );
  }

  void _record(String id, String state, {int? status}) {
    _need(!_broken && !_finished);
    try {
      final path = File('${root.path}/${_seq.toString().padLeft(3, '0')}.json');
      path.createSync(exclusive: true);
      final out = path.openSync(mode: FileMode.writeOnly);
      try {
        out.writeStringSync(
          jsonEncode({
            'seq': _seq,
            'slot': id,
            'state': state,
            'http_status': ?status,
            'evidence': 'SYNTHETIC_LOOPBACK_ONLY',
          }),
        );
        out.flushSync();
      } finally {
        out.closeSync();
      }
      _seq++;
      _states[id] = state;
    } catch (_) {
      _broken = true;
      throw const Sr2JournalFailure();
    }
  }

  void _proof(Sr2SyntheticAdminProof proof) {
    _need(
      proof.rows == 34 &&
          proof.healthy &&
          proof.schemaUnchanged &&
          jsonEncode(proof.namespace) == jsonEncode(namespace) &&
          jsonEncode(proof.owners) == jsonEncode(owners),
    );
  }

  void preflight(Sr2SyntheticAdminProof proof) {
    _need(_cursor == 0);
    _proof(proof);
    for (final id in ['PROJECT_PRE', 'EXACT34_PRE']) {
      _record(id, 'VERIFIED_SYNTHETIC_ADMIN');
      _cursor++;
    }
  }

  void reserve(String id, {required bool cleanup}) {
    _need(_cursor >= 2 && !_broken && !_finished && !_states.containsKey(id));
    if (_active != null) {
      _record(_active!, 'UNKNOWN_OR_UNVERIFIED');
      _active = null;
      _cursor++;
      _failed = true;
    }
    final target = ordered.indexOf(id);
    _need(target >= _cursor && target < 20);
    if (cleanup) {
      _need(id == sdkId(17) || id == sdkId(18));
      while (_cursor < target) {
        _record(ordered[_cursor++], 'SKIPPED_NO_DISPATCH');
        _failed = true;
      }
    } else {
      _need(!_failed && target == _cursor);
    }
    _record(id, 'RESERVED_BEFORE_SOCKET');
    _active = id;
  }

  void dispatch(String id) {
    _need(_active == id && _states[id] == 'RESERVED_BEFORE_SOCKET');
    _record(id, 'DISPATCHED_ONCE');
  }

  void response(String id, int status) {
    _need(_active == id && _states[id] == 'DISPATCHED_ONCE');
    _record(id, 'HTTP_OBSERVED_UNVERIFIED', status: status);
  }

  void verified(String id) {
    _need(_active == id && _states[id] == 'HTTP_OBSERVED_UNVERIFIED');
    _record(id, 'VERIFIED');
    _active = null;
    _cursor++;
  }

  void failOutstanding() {
    _failed = true;
    if (_active != null) {
      _record(_active!, 'UNKNOWN_OR_UNVERIFIED');
      _active = null;
      _cursor++;
    }
  }

  bool postflight(Sr2SyntheticAdminProof proof) {
    _proof(proof);
    if (_active != null) failOutstanding();
    while (_cursor < 20) {
      _record(ordered[_cursor++], 'SKIPPED_NO_DISPATCH');
      _failed = true;
    }
    for (final id in ['EXACT34_POST', 'PROJECT_POST']) {
      _record(id, 'VERIFIED_SYNTHETIC_ADMIN');
      _cursor++;
    }
    _finished = true;
    return !_failed &&
        !_broken &&
        [
          for (var i = 1; i <= 18; i++) sdkId(i),
        ].every((id) => _states[id] == 'VERIFIED');
  }

  Map<String, Object?> get summary => {
    'kind': 'SYNTHETIC_DURABLE_SDK_JOURNAL',
    'live_permitted': false,
    'events': _seq,
    'completed': _finished && !_failed && !_broken,
    'states': Map<String, String>.unmodifiable(_states),
  };
}
