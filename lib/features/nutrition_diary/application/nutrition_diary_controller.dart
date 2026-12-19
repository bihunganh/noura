import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/application/auth_controller.dart';
import '../../auth/domain/auth_models.dart';
import '../../food_logging/domain/food_diary.dart';
import '../data/nutrition_diary_reader.dart';
import '../domain/nutrition_diary_read.dart';

/// Each load gets an isolated source, including refreshes of the same date.
/// Startup supplies the authenticated adapter; no production fixture fallback.
typedef NutritionDiarySourceFactory = NutritionDiaryPageSource Function();

final nutritionDiarySourceProvider = Provider<NutritionDiarySourceFactory?>(
  (ref) => null,
);
final nutritionDiaryClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// A civil date for grouping meals, never used to check a credential expiry.
final nutritionDiaryCalendarProvider = Provider<DateTime Function()>(
  (ref) => ref.watch(nutritionDiaryClockProvider),
);
final nutritionDiaryTimeoutProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 15),
);

enum NutritionDiaryPhase { locked, unavailable, loading, ready, failed }

final class NutritionDiaryViewState {
  const NutritionDiaryViewState({
    required this.date,
    required this.phase,
    this.day,
  });

  final String date;
  final NutritionDiaryPhase phase;
  final NutritionDiaryDay? day;
}

final nutritionDiaryControllerProvider =
    NotifierProvider<NutritionDiaryController, NutritionDiaryViewState>(
      NutritionDiaryController.new,
    );

class NutritionDiaryController extends Notifier<NutritionDiaryViewState> {
  NutritionDiarySession? _session;
  int _request = 0;
  bool _closed = false;
  bool _awaitingProfile = false;

  late String _lastCivilDate;
  Future<void> checkDayBoundary() async {
    if (_closed || !ref.mounted) return;
    final previous = _lastCivilDate;
    final today = _today;
    if (today == previous) return;
    _lastCivilDate = today;
    if (state.date == previous) await selectDate(today);
  }

  String get _today => diaryDate(ref.read(nutritionDiaryCalendarProvider)());

  @override
  NutritionDiaryViewState build() {
    _lastCivilDate = _today;
    final gateway = ref.read(authenticationGatewayProvider);
    final auth = ref.read(authControllerProvider).session;
    _session = _createSession(auth);
    // The raw auth event invalidates data before profile resolution completes.
    final subscription = gateway.sessionChanges.listen(
      (_) => _invalidateAuthentication(),
      onError: (Object error, StackTrace stack) => _invalidateAuthentication(),
    );
    ref.onDispose(() {
      _closed = true;
      _request++;
      _session = null;
      unawaited(subscription.cancel());
    });
    ref.listen(authControllerProvider, (previous, next) {
      if (identical(previous?.session, next.session)) return;
      _awaitingProfile = false;
      _lastCivilDate = _today;
      _session = _createSession(next.session);
      _request++;
      state = NutritionDiaryViewState(date: _today, phase: _idlePhase);
      _scheduleLoad();
    });
    ref.listen(nutritionDiarySourceProvider, (previous, next) {
      _request++;
      state = NutritionDiaryViewState(date: state.date, phase: _idlePhase);
      _scheduleLoad();
    });
    _scheduleLoad();
    return NutritionDiaryViewState(date: _today, phase: _idlePhase);
  }

  NutritionDiarySession? _createSession(AuthSessionState auth) {
    final owner = auth.userId;
    if (auth.status != AuthStatus.signedInComplete ||
        owner == null ||
        owner.trim().isEmpty ||
        ref.read(authenticationGatewayProvider).currentSession?.userId !=
            owner) {
      return null;
    }
    return NutritionDiarySession(owner);
  }

  NutritionDiarySession? _currentSession() {
    if (_closed || !ref.mounted || _awaitingProfile) return null;
    final session = _session;
    final auth = ref.read(authControllerProvider).session;
    if (session == null ||
        auth.status != AuthStatus.signedInComplete ||
        auth.userId != session.ownerId ||
        ref.read(authenticationGatewayProvider).currentSession?.userId !=
            session.ownerId) {
      return null;
    }
    return session;
  }

  NutritionDiaryPhase get _idlePhase => _currentSession() == null
      ? NutritionDiaryPhase.locked
      : ref.read(nutritionDiarySourceProvider) == null
      ? NutritionDiaryPhase.unavailable
      : NutritionDiaryPhase.loading;

  void _invalidateAuthentication() {
    if (_closed || !ref.mounted) return;
    _awaitingProfile = true;
    _session = null;
    _request++;
    state = NutritionDiaryViewState(
      date: _today,
      phase: NutritionDiaryPhase.locked,
    );
  }

  void _scheduleLoad() {
    // An explicit refresh, date selection, or auth change may have taken
    // ownership before this deferred initial read gets a chance to start.
    final scheduled = _request;
    Future.microtask(() {
      if (scheduled != _request) return;
      if (!_closed && ref.mounted) unawaited(reload());
    });
  }

  Future<void> selectDate(String date) async {
    validateNutritionDiaryReadDate(date);
    _request++;
    state = NutritionDiaryViewState(date: date, phase: _idlePhase);
    await reload();
  }

  Future<void> reload() async {
    if (_closed || !ref.mounted) return;
    final request = ++_request;
    final session = _currentSession();
    final sourceFactory = ref.read(nutritionDiarySourceProvider);
    final date = state.date;
    if (session == null || sourceFactory == null) {
      state = NutritionDiaryViewState(date: date, phase: _idlePhase);
      return;
    }
    bool current() =>
        !_closed &&
        ref.mounted &&
        request == _request &&
        identical(_currentSession(), session);

    state = NutritionDiaryViewState(
      date: date,
      phase: NutritionDiaryPhase.loading,
    );
    try {
      final reader = NutritionDiaryReader(
        source: sourceFactory(),
        currentSession: () => current() ? session : null,
      );
      final day = await reader
          .readDay(session: session, date: date)
          .timeout(ref.read(nutritionDiaryTimeoutProvider));
      if (!current()) return;
      state = NutritionDiaryViewState(
        date: date,
        phase: NutritionDiaryPhase.ready,
        day: day,
      );
    } catch (_) {
      if (!current()) return;
      _request++; // Also stops late pages after a timeout or transport failure.
      state = NutritionDiaryViewState(
        date: date,
        phase: NutritionDiaryPhase.failed,
      );
    }
  }
}
