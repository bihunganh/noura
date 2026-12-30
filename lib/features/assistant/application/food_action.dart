import 'dart:async';
import '../../nutrition_diary/domain/meal_names.dart';
import '../../../core/vi_format.dart';
import '../../food_logging/domain/food_diary.dart';
import '../../nutrition_diary/domain/nutrition_food.dart';
import '../domain/assistant_action.dart';
import 'action_coordinator.dart';

/// Signature and session checks belong to the server. This proof never
/// enters SQLite, analytics, chat history or another user's session.
final class FoodProof {
  FoodProof(
    this.command,
    this.nutrients,
    this.expiresAt,
    this.challenge,
    this.source,
  );
  final NutritionLogCommand command;
  final FoodNutrition nutrients;
  final DateTime expiresAt;
  final String challenge;
  final NutritionFoodSource source;
  @override
  String toString() => 'FoodProof(redacted)';
}

abstract interface class FoodProofGateway {
  Future<FoodProof> preview(NutritionLogCommand command);
  Future<NutritionLogReceipt> execute(FoodProof ticket);
  Future<NutritionLogReceipt?> lookup(NutritionLogCommand command);
}

enum FoodRecoveryStage { unknown, expired, closed, applied }

/// No server details, identifiers or input values cross the UI boundary.
enum FoodSubmitIssue {
  journal,
  stale,
  timeout,
  access,
  conflict,
  rejectedInput,
  receipt,
  transport,
}

final class FoodSubmitFailure implements Exception {
  const FoodSubmitFailure(this.issue);
  final FoodSubmitIssue issue;
}

final class FoodRecovery {
  const FoodRecovery.unknown()
    : stage = FoodRecoveryStage.unknown,
      receipt = null;
  const FoodRecovery.expired()
    : stage = FoodRecoveryStage.expired,
      receipt = null;
  const FoodRecovery.closed()
    : stage = FoodRecoveryStage.closed,
      receipt = null;
  const FoodRecovery.applied(NutritionLogReceipt this.receipt)
    : stage = FoodRecoveryStage.applied;
  final FoodRecoveryStage stage;
  final NutritionLogReceipt? receipt;
}

abstract interface class FoodRecoveryGateway implements FoodProofGateway {
  Future<FoodRecovery> resolve(
    NutritionLogCommand command, {
    required bool closeExpired,
  });
}

final class FoodActions {
  FoodActions({
    required this.owner,
    required this.current,
    required this.store,
    required this.gateway,
    required this.now,
    this.calendar,
    required this.nextKey,
    this.onReceipt,
    this.onJournalChanged,
  });
  final void Function(String date)? onReceipt;
  final void Function()? onJournalChanged;
  void _notifyJournal() {
    try {
      onJournalChanged?.call();
    } catch (_) {
      /* Only a hint. Keep durable state authoritative. */
    }
  }

  NutritionLogCommand? _submitted;
  FoodSubmitIssue? _issue;
  FoodSubmitIssue? get issue => _issue;
  final String owner;
  final bool Function() current;
  final DateTime Function() now;
  final DateTime Function()? calendar;
  final String Function() nextKey;
  final NutritionPendingStore store;
  final FoodProofGateway gateway;
  static const _approved = {
    'fdc:2646170',
    'fdc:171477',
    'fdc:173424',
    'fdc:169757',
    'fdc:1105314',
    'fdc:171413',
  };
  static bool eligible(NutritionFood f) =>
      f.kind == 'catalog' &&
      f.source?.type == 'usda_fdc' &&
      _approved.contains(f.source?.reference) &&
      f.portionId == null;
  static bool _same(NutritionLogCommand a, NutritionLogCommand b) =>
      a.key == b.key &&
      a.foodId == b.foodId &&
      a.kind == b.kind &&
      a.date == b.date &&
      a.mealNumber == b.mealNumber &&
      a.grams.decimal == b.grams.decimal &&
      a.portionId == b.portionId &&
      a.foodName == b.foodName &&
      a.assistant &&
      b.assistant;
  Future<PreparedAction> prepare(
    FoodInput input,
    NutritionFood selected,
  ) async {
    if (!current() ||
        !eligible(selected) ||
        await store.load(owner) != null ||
        !current()) {
      throw StateError('Kiểm tra món và giao dịch đang chờ.');
    }
    validateDiaryDate(input.day, (calendar ?? now)());
    final cmd = NutritionLogCommand(
      key: nextKey(),
      foodId: selected.id,
      kind: 'catalog',
      foodName: selected.name,
      date: input.day,
      grams: input.grams,
      mealNumber: mealNumberForNewLog(input.meal),
      assistant: true,
      namedMeal: true,
    );
    if (!current()) throw StateError('Phiên đã đổi.');
    final proof = await gateway
        .preview(cmd)
        .timeout(const Duration(seconds: 12));
    final expected = selected.per100g.forGrams(input.grams);
    final source = selected.source!;
    nutritionId(proof.challenge);
    if (!current() ||
        !_same(cmd, proof.command) ||
        !proof.expiresAt.isUtc ||
        proof.source.type != source.type ||
        proof.source.version != source.version ||
        proof.source.reference != source.reference ||
        proof.source.preparation != source.preparation ||
        proof.source.attribution != source.attribution ||
        FoodNutrition.keys.any(
          (k) => expected.values[k]!.units != proof.nutrients.values[k]!.units,
        )) {
      throw StateError('Nguồn đã thay đổi. Vui lòng chọn lại.');
    }
    bool valid() => current() && now().toUtc().isBefore(proof.expiresAt);
    final values = proof.nutrients.toJson();
    return PreparedAction(
      input: input,
      summary:
          '${selected.name} · ${source.preparation}\n${viDay(cmd.date)} · ${mealName(cmd.mealNumber)} · ${viNumber(cmd.grams.decimal)} g\n${values["kcal"]} kcal · Đạm ${values["protein"]} g · Tinh bột và đường ${values["carb"]} g · Chất béo ${values["fat"]} g\n${source.reference} · ${source.version} · ${source.attribution} · Dữ liệu thử nghiệm',
      warnings: const [],
      valid: valid,
      discard: () {},
      submit: () async {
        if (!valid()) throw const NotSubmitted();
        _issue = FoodSubmitIssue.journal;
        try {
          validateDiaryDate(cmd.date, (calendar ?? now)());
          try {
            await store.save(owner, cmd);
          } finally {
            // Storage may have committed even if the caller observed an error.
            _notifyJournal();
          }
        } catch (_) {
          // The store can fail either before or after a local commit.
          // Recheck that exact queue. Never clear or send an uncertain entry.
          if (!current()) return false;
          final persisted = await store.load(owner);
          if (persisted == null) throw const NotSubmitted();
          if (_same(cmd, persisted)) _submitted = cmd;
          return false;
        }
        _submitted = cmd;
        _issue = FoodSubmitIssue.stale;
        if (!valid()) return false;
        _issue = FoodSubmitIssue.transport;
        try {
          final r = await gateway
              .execute(proof)
              .timeout(const Duration(seconds: 12));
          _issue = FoodSubmitIssue.journal;
          final ok = await _retire(cmd, r);
          if (ok) _issue = null;
          return ok;
        } on FoodSubmitFailure catch (e) {
          _issue = e.issue;
          return false;
        } on TimeoutException {
          _issue = FoodSubmitIssue.timeout;
          return false;
        }
      },
    );
  }

  Future<bool> _retire(NutritionLogCommand cmd, NutritionLogReceipt r) async {
    if (!current() || r.version != 1) return false;
    nutritionId(r.id);
    final pending = await store.load(owner);
    if (!current() || pending == null || !_same(pending, cmd)) return false;
    await rememberMeal(store, owner, pending, r);
    if (!current()) return false;
    await store.remove(owner, cmd.key);
    _notifyJournal();
    // View disposal during cleanup must not suppress the host refresh.
    // onReceipt owns its own session and request guards.
    try {
      onReceipt?.call(cmd.date);
    } catch (_) {
      /* Receipt remains definitive. */
    }
    return current();
  }

  /// An empty lookup never releases pending. Only a durable server closure
  /// or an exact receipt may retire the displayed command.
  Future<FoodRecoveryStage> recover(
    NutritionLogCommand expected, {
    bool closeExpired = false,
  }) async {
    const unknown = FoodRecoveryStage.unknown;
    if (!current() || !expected.assistant) {
      return unknown;
    }
    final cmd = await store.load(owner);
    if (!current() || cmd == null || !_same(expected, cmd)) {
      return unknown;
    }
    final api = gateway;
    if (api is! FoodRecoveryGateway) {
      if (closeExpired) {
        return unknown;
      }
      return await reconcile(expectedKey: cmd.key)
          ? FoodRecoveryStage.applied
          : unknown;
    }
    final resolution = await api
        .resolve(cmd, closeExpired: closeExpired)
        .timeout(const Duration(seconds: 12));
    if (!current()) {
      return unknown;
    }
    if (resolution.stage == FoodRecoveryStage.applied) {
      return await _retire(cmd, resolution.receipt!)
          ? FoodRecoveryStage.applied
          : unknown;
    }
    final frozen = await store.load(owner);
    if (!current() || frozen == null || !_same(frozen, cmd)) {
      return unknown;
    }
    if (resolution.stage == FoodRecoveryStage.closed) {
      await store.remove(owner, cmd.key);
      _notifyJournal();
      if (!current()) {
        return unknown;
      }
    }
    return resolution.stage;
  }

  /// A lookup from the original preview may never close a ticket or send a
  /// command. Preserve terminal states stripped by the legacy nullable lookup.
  Future<FoodRecoveryStage> checkSubmitted() async {
    final cmd = _submitted;
    if (!current() || cmd == null) return FoodRecoveryStage.unknown;
    return recover(cmd);
  }

  /// A missing receipt never authorizes a resend or a new command key.
  Future<bool> reconcile({String? expectedKey}) async {
    final key = expectedKey ?? _submitted?.key;
    if (!current() || key == null) return false;
    final cmd = await store.load(owner);
    if (cmd == null || !cmd.assistant || !current() || cmd.key != key) {
      return false;
    }
    final receipt = await gateway
        .lookup(cmd)
        .timeout(const Duration(seconds: 12));
    if (receipt == null || !current()) return false;
    return _retire(cmd, receipt);
  }
}
