import '../../nutrition_diary/application/nutrition_add_controller.dart';
import '../application/food_action.dart';

typedef RecoverySource =
    FoodRecoveryGateway Function(String owner, bool Function() current);

/// Independent of the Review route, selected phase, microphone and write flags.
DiaryRecoveryPort diaryRecovery(RecoverySource source) =>
    ({
      required owner,
      required pending,
      required store,
      required current,
      required closeExpired,
    }) async {
      if (!current() || !pending.assistant) return DiaryRecovery.unknown;
      final service = FoodActions(
        owner: owner,
        current: current,
        store: store,
        gateway: source(owner, current),
        now: DateTime.now,
        nextKey: () => throw StateError('Recovery only'),
      );
      final stage = await service.recover(pending, closeExpired: closeExpired);
      return switch (stage) {
        FoodRecoveryStage.applied => DiaryRecovery.applied,
        FoodRecoveryStage.closed => DiaryRecovery.closed,
        FoodRecoveryStage.expired => DiaryRecovery.expired,
        FoodRecoveryStage.unknown => DiaryRecovery.unknown,
      };
    };
