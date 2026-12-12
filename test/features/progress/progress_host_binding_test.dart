import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_host_binding.dart';

import 'progress_controller_test.dart' as fixture;

class Source extends ChangeNotifier implements ProgressHostSessionSource {
  ProgressSessionScope? value;
  bool throws = false;
  @override
  ProgressSessionScope? get scope {
    if (throws) throw StateError('unavailable');
    return value;
  }

  void replace(ProgressSessionScope? next) {
    value = next;
    notifyListeners();
  }
}

AuthSessionState signedIn(String owner) =>
    AuthSessionState(status: AuthStatus.signedInComplete, userId: owner);
ProgressSessionScope scope(String owner) =>
    ProgressSessionScope(ownerId: owner, isCurrent: () => true);

void main() {
  late Source source;
  late ValueNotifier<AuthSessionState> auth;
  late ProgressController controller;
  ProgressHostBinding? host;

  setUp(() {
    source = Source();
    auth = ValueNotifier(signedIn('A'));
    host = null;
  });
  tearDown(() {
    host?.dispose();
    controller.dispose();
    auth.dispose();
    source.dispose();
  });

  test('disconnected signed-in profile shows unavailable, signout locks', () {
    controller = ProgressController(
      gateway: null,
      initialRange: fixture.range,
      idFactory: () => 'id',
    );
    host = ProgressHostBinding(controller: controller, auth: auth);
    expect(controller.state.phase, ProgressViewPhase.unavailable);
    expect(controller.state.canCommit, isFalse);
    auth.value = const AuthSessionState(status: AuthStatus.signedOut);
    expect(controller.state.phase, ProgressViewPhase.locked);
    auth.value = signedIn('B');
    expect(controller.state.phase, ProgressViewPhase.unavailable);
  });

  test('completed profile alone cannot authorize a configured gateway', () {
    final gateway = fixture.Gateway((s, r) async => fixture.result(s, r));
    controller = ProgressController(
      gateway: gateway,
      initialRange: fixture.range,
      idFactory: () => 'id',
    );
    host = ProgressHostBinding(controller: controller, auth: auth);
    expect(controller.state.phase, ProgressViewPhase.locked);
    expect(gateway.calls, 0);
  });

  test('owner mismatch, incomplete profile and failing source never read', () {
    final gateway = fixture.Gateway((s, r) async => fixture.result(s, r));
    controller = ProgressController(
      gateway: gateway,
      initialRange: fixture.range,
      idFactory: () => 'id',
    );
    source.value = scope('B');
    host = ProgressHostBinding(
      controller: controller,
      auth: auth,
      source: source,
    );
    expect(controller.state.phase, ProgressViewPhase.locked);
    auth.value = const AuthSessionState(
      status: AuthStatus.signedInIncomplete,
      userId: 'B',
    );
    source.replace(scope('B'));
    expect(gateway.calls, 0);
    source.throws = true;
    auth.value = signedIn('B');
    expect(controller.state.phase, ProgressViewPhase.locked);
    expect(gateway.calls, 0);
  });

  for (final sameOwner in [false, true]) {
    test(
      'replacement clears snapshot/draft and rejects stale read, same owner=$sameOwner',
      () async {
        final pending = Completer<ProgressReadResult>();
        final first = scope('A');
        final replacement = scope(sameOwner ? 'A' : 'B');
        var calls = 0;
        final gateway = fixture.Gateway(
          (s, r) => ++calls == 2
              ? pending.future
              : Future.value(fixture.result(s, r)),
        );
        controller = ProgressController(
          gateway: gateway,
          initialRange: fixture.range,
          idFactory: () => 'id',
          clock: () => fixture.now,
        );
        source.value = first;
        host = ProgressHostBinding(
          controller: controller,
          auth: auth,
          source: source,
        );
        await Future<void>.delayed(Duration.zero);
        expect(controller.state.snapshot!.ownerId, 'A');
        controller.preparePhaseText(
          expectedVersion: 0,
          startDate: '2026-12-13',
          endDate: '2026-12-20',
          name: 'Draft A',
          objective: 'Goal',
        );
        expect(controller.state.preview, isNotNull);
        final stale = controller.reload();
        source.replace(replacement);
        if (!sameOwner) {
          expect(controller.state.phase, ProgressViewPhase.locked);
          auth.value = signedIn('B');
        }
        expect(controller.state.snapshot, isNull);
        expect(controller.state.preview, isNull);
        await Future<void>.delayed(Duration.zero);
        expect(controller.state.snapshot!.ownerId, replacement.ownerId);
        pending.complete(
          fixture.result(first, fixture.range, phaseVersion: 99),
        );
        await stale;
        expect(controller.state.snapshot!.revision, 'revision-1');
        expect(controller.state.snapshot!.ownerId, replacement.ownerId);
        expect(gateway.calls, 3);
      },
    );
  }

  test(
    'disposal detaches and locks without disposing borrowed objects',
    () async {
      final pending = Completer<ProgressReadResult>();
      final current = scope('A');
      final gateway = fixture.Gateway((s, r) => pending.future);
      controller = ProgressController(
        gateway: gateway,
        initialRange: fixture.range,
        idFactory: () => 'id',
        clock: () => fixture.now,
      );
      source.value = current;
      host = ProgressHostBinding(
        controller: controller,
        auth: auth,
        source: source,
      );
      host!.dispose();
      expect(controller.state.phase, ProgressViewPhase.locked);
      auth.value = signedIn('B');
      source.replace(scope('B'));
      pending.complete(fixture.result(current, fixture.range));
      await Future<void>.delayed(Duration.zero);
      expect(controller.state.snapshot, isNull);
      expect(gateway.calls, 1);
      await controller.bind(null); // controller remains caller-owned
      host = null;
    },
  );
}
