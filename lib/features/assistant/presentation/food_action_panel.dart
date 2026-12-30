import 'dart:async';
import '../../../core/vi_format.dart';
import '../../nutrition_diary/presentation/food_source_details.dart';
import 'package:flutter/material.dart';
import '../../nutrition_diary/domain/meal_names.dart';
import '../application/food_refresh.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../nutrition_diary/application/nutrition_add_controller.dart';
import '../../nutrition_diary/application/nutrition_diary_controller.dart';
import '../../nutrition_diary/domain/nutrition_food.dart';
import '../../progress_review/application/review_providers.dart';
import '../application/action_coordinator.dart';
import '../application/food_action.dart';
import '../application/food_search.dart';
import '../domain/assistant_action.dart';
import '../domain/assistant_scope.dart';

void Function() _journalListener(BuildContext context, AssistantScope scope) {
  final container = ProviderScope.containerOf(context, listen: false);
  final owner = scope.selection.owner;
  return () {
    if (container.exists(nutritionAddControllerProvider)) {
      container
          .read(nutritionAddControllerProvider.notifier)
          .assistantJournalChanged(owner);
    }
  };
}

void Function(String) _receiptRefresh(
  BuildContext context,
  AssistantScope scope,
) {
  final container = ProviderScope.containerOf(context, listen: false);
  final host = container.read(reviewAppHostProvider);
  return (date) {
    if (host == null ||
        !scope.current ||
        !identical(host.controller, scope.controller)) {
      return;
    }
    bool current() =>
        scope.current &&
        host.current &&
        identical(host.controller.currentRequest, scope.lease.request);
    unawaited(
      refreshAfterFood(
        current: current,
        diary: () async {
          await container
              .read(nutritionDiaryControllerProvider.notifier)
              .selectDate(date);
        },
        review: () => host.select(scope.selection),
      ),
    );
  };
}

/// Explicit host override required after review of the backend contract.
/// A closed host never makes even a catalog query from voice input.
typedef FoodProofFactory = FoodProofGateway Function(AssistantScope scope);
final foodProofFactoryProvider = Provider<FoodProofFactory?>((_) => null);

/// New screen / fresh session, read only the owner's original journal entry.
/// Reconciliation never uses preview or execute, even after an empty lookup.
class FoodReceiptCheck extends ConsumerStatefulWidget {
  const FoodReceiptCheck({super.key, required this.scope});
  final AssistantScope scope;
  @override
  ConsumerState<FoodReceiptCheck> createState() => _FoodReceiptCheckState();
}

class _FoodReceiptCheckState extends ConsumerState<FoodReceiptCheck> {
  bool busy = false;
  String message = '';
  NutritionLogCommand? expired;
  Future<void> check({NutritionLogCommand? close}) async {
    final scope = widget.scope;
    if (busy ||
        !scope.current ||
        (close != null && !identical(close, expired))) {
      return;
    }
    final factory = ref.read(foodProofFactoryProvider),
        host = ref.read(reviewAppHostProvider);
    if (factory == null ||
        host == null ||
        !identical(scope.controller, host.controller)) {
      return;
    }
    bool current() =>
        mounted &&
        scope.current &&
        identical(factory, ref.read(foodProofFactoryProvider));
    setState(() {
      busy = true;
      message = '';
      expired = null;
    });
    var saved = false;
    try {
      final owner = scope.selection.owner,
          store = ref.read(nutritionPendingStoreProvider);
      final pending = await store.load(owner);
      if (!mounted || !current()) return;
      if (pending == null || !pending.assistant) {
        message = 'Không có món nào đang chờ lưu.';
        return;
      }
      final api = FoodActions(
        owner: owner,
        current: current,
        store: store,
        gateway: factory(scope),
        now: ref.read(nutritionDiaryClockProvider),
        calendar: ref.read(nutritionDiaryCalendarProvider),
        nextKey: () => throw StateError('Lookup only'),
        onJournalChanged: _journalListener(context, scope),
        onReceipt: _receiptRefresh(context, scope),
      );
      final result = await api.recover(
        close ?? pending,
        closeExpired: close != null,
      );
      if (!current()) {
        return;
      }
      if (result == FoodRecoveryStage.expired) {
        expired = pending;
        message =
            'Bản xem trước đã hết hạn. Món này chưa được lưu. Bạn có thể đóng yêu cầu để nhập lại.';
        return;
      }
      if (result == FoodRecoveryStage.closed) {
        message = 'Đã đóng yêu cầu chưa ghi. Không có món mới trong nhật ký.';
        if (!mounted) {
          return;
        }
        ScaffoldMessenger.maybeOf(
          context,
        )?.showSnackBar(SnackBar(content: Text(message)));
        await host.select(scope.selection);
        return;
      }
      saved = result == FoodRecoveryStage.applied;
      if (!current()) return;
      if (!saved) {
        message = 'Chưa xác minh được. Không tạo lại yêu cầu.';
        return;
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Đã xác minh món đã lưu. Kiểm tra Nhật ký.'),
        ),
      );
    } catch (_) {
      message = saved
          ? 'Đã lưu, hãy tải lại Nhật ký.'
          : 'Chưa xác minh được. Không gửi lại.';
    } finally {
      if (current()) {
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.scope.current || ref.watch(foodProofFactoryProvider) == null) {
      return const SizedBox.shrink();
    }
    return Column(
      children: [
        TextButton(
          onPressed: busy ? null : () => check(),
          child: const Text('Kiểm tra món đang chờ từ lần trước'),
        ),
        if (message.isNotEmpty) Text(message),
        if (expired case final command?) ...[
          Text(
            [
              command.foodName ?? 'Món ăn',
              '${viNumber(command.grams.decimal)} g',
              viDay(command.date),
              storedMealName(command.mealNumber, named: command.namedMeal),
            ].join(' · '),
          ),
          OutlinedButton(
            onPressed: busy ? null : () => check(close: command),
            child: const Text('Đóng yêu cầu đã hết hạn'),
          ),
        ],
      ],
    );
  }
}

class FoodActionPanel extends ConsumerStatefulWidget {
  const FoodActionPanel({super.key, required this.input, required this.scope});
  final FoodInput input;
  final AssistantScope scope;
  @override
  ConsumerState<FoodActionPanel> createState() => _FoodActionPanelState();
}

class _FoodActionPanelState extends ConsumerState<FoodActionPanel> {
  bool busy = false;
  String message = '';
  List<NutritionFood> choices = const [];
  ActionCoordinator? action;
  FoodActions? service;
  NutritionFood? reviewed;
  bool reconciled = false;
  bool closed = false;
  bool get live => mounted && widget.scope.current;
  @override
  void dispose() {
    action?.revoke();
    super.dispose();
  }

  Future<void> search() async {
    if (!live || busy || ref.read(foodProofFactoryProvider) == null) return;
    final source = ref.read(nutritionFoodGatewayProvider);
    if (source == null) return;
    setState(() {
      busy = true;
      message = '';
      choices = const [];
    });
    try {
      final scope = widget.scope;
      final factory = ref.read(foodProofFactoryProvider);
      bool current() =>
          live &&
          scope.current &&
          identical(factory, ref.read(foodProofFactoryProvider)) &&
          identical(source, ref.read(nutritionFoodGatewayProvider));
      final rows = await findCatalogFoods(
        input: widget.input,
        owner: scope.selection.owner,
        source: source,
        current: current,
      );
      if (!current()) return;
      choices = rows;
      message = choices.isEmpty
          ? 'Không tìm thấy món phù hợp. Sửa tên món để tìm lại.'
          : 'Chọn đúng món và cách chế biến.';
    } on IncompleteFoodSearch {
      message =
          'Chưa đọc hết danh mục. Hãy nhập tên món cụ thể hơn hoặc tìm trong Nhật ký.';
    } catch (_) {
      message = 'Chưa đọc được danh mục. Hãy thử lại.';
    } finally {
      if (live) setState(() => busy = false);
    }
  }

  Future<void> choose(NutritionFood food) async {
    final factory = ref.read(foodProofFactoryProvider);
    if (factory == null || busy || !live || !choices.contains(food)) return;
    setState(() {
      busy = true;
      message = '';
    });
    try {
      final scope = widget.scope;
      bool bound() =>
          live &&
          scope.current &&
          identical(factory, ref.read(foodProofFactoryProvider));
      final api = FoodActions(
        owner: scope.selection.owner,
        current: bound,
        store: ref.read(nutritionPendingStoreProvider),
        gateway: factory(scope),
        now: ref.read(nutritionDiaryClockProvider),
        calendar: ref.read(nutritionDiaryCalendarProvider),
        nextKey: nutritionUuid,
        onJournalChanged: _journalListener(context, scope),
        onReceipt: _receiptRefresh(context, scope),
      );
      service = api;
      final flow = action = ActionCoordinator(
        bound,
        (v) => api.prepare(v as FoodInput, food),
      );
      await flow.review(widget.input);
      if (live && identical(flow, action) && flow.preview != null) {
        reviewed = food;
      }
      if (live && flow.preview == null) {
        message =
            'Chưa lấy được bản xem trước. Kiểm tra lần lưu trước. Nếu vừa chọn nhiều lần, hãy đợi 60 giây.';
      }
    } catch (_) {
      message = 'Chưa thể chuẩn bị bản ghi.';
    } finally {
      if (live) setState(() => busy = false);
    }
  }

  Future<void> confirm(PreparedAction? ticket) async {
    if (!live || busy || service == null) return;
    final host = ref.read(reviewAppHostProvider), scope = widget.scope;
    if (host == null || !identical(host.controller, scope.controller)) return;
    setState(() => busy = true);
    var saved = false;
    try {
      if (ticket == null) {
        final outcome = await service!.checkSubmitted();
        if (!live) return;
        if (outcome == FoodRecoveryStage.expired) {
          message =
              'Yêu cầu đã hết hạn và chưa ghi. Vào Thêm món ăn để kiểm tra và đóng yêu cầu. Không gửi lại.';
          return;
        }
        if (outcome == FoodRecoveryStage.closed) {
          closed = true;
          message = 'Đã đóng yêu cầu hết hạn. Không ghi món mới.';
          return;
        }
        saved = outcome == FoodRecoveryStage.applied;
        reconciled = saved;
      } else {
        await action!.confirm(ticket, warningsAccepted: true);
        saved = action!.stage == ActionStage.applied;
        if (!saved && action!.stage == ActionStage.rejected) {
          message =
              'Chưa gửi yêu cầu. Kiểm tra bộ nhớ và ngày, rồi chọn lại món.';
          return;
        }
        if (!saved && action!.stage == ActionStage.idle) {
          message = 'Bản xem trước hết hiệu lực. Chọn lại món để kiểm tra.';
          return;
        }
      }
      if (!live) return;
      if (!saved) {
        final detail = ticket == null
            ? ''
            : switch (service!.issue) {
                FoodSubmitIssue.journal => 'Kiểm tra các món chưa lưu.',
                FoodSubmitIssue.stale =>
                  'Cần kiểm tra lại phiên hoặc bản xem trước.',
                FoodSubmitIssue.timeout => 'Đã hết thời gian chờ.',
                FoodSubmitIssue.access => 'Hãy kiểm tra lại đăng nhập.',
                FoodSubmitIssue.conflict => 'Món này có thể đã thay đổi.',
                FoodSubmitIssue.rejectedInput => 'Thông tin món chưa hợp lệ.',
                FoodSubmitIssue.receipt => 'Chưa nhận được xác nhận lưu.',
                FoodSubmitIssue.transport => 'Không nhận được phản hồi hợp lệ.',
                null => '',
              };
        message = [
          'Chưa rõ món đã lưu chưa. Đừng gửi lại.',
          if (detail.isNotEmpty) detail,
          'Kiểm tra kết quả tại đây hoặc trong Thêm món ăn.',
        ].join(' ');
        return;
      }
      message = 'Đã lưu. Đang tải lại Nhật ký và Tổng kết.';
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    } catch (_) {
      message = saved
          ? 'Đã lưu. Hãy tải lại nhật ký.'
          : 'Chưa xác định được kết quả.';
    } finally {
      if (live) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.scope.current) return const SizedBox.shrink();
    if (ref.watch(foodProofFactoryProvider) == null) {
      return const Text(
        'Chức năng ghi bằng trợ lý đang đóng. Bạn có thể thêm món từ Nhật ký.',
      );
    }
    final p = action?.preview;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (message.isNotEmpty) Text(message),
        if (busy)
          const LinearProgressIndicator()
        else if (closed)
          const SizedBox.shrink()
        else if (reconciled)
          const Text('Đã kiểm tra kết quả lưu.')
        else if (action?.stage == ActionStage.unknown)
          OutlinedButton(
            onPressed: () => confirm(null),
            child: const Text('Kiểm tra kết quả lưu'),
          )
        else if (p != null && reviewed != null) ...[
          _VerifiedMeal(food: reviewed!, input: p.input as FoodInput),
          OutlinedButton(
            onPressed: () => setState(() {
              action?.cancel();
              message = 'Đã hủy bản xem trước.';
            }),
            child: const Text('Hủy hoặc sửa'),
          ),
          FilledButton(
            onPressed: () => confirm(p),
            child: const Text('Xác nhận ghi nhật ký'),
          ),
        ] else if (action?.stage != ActionStage.applied) ...[
          OutlinedButton(
            onPressed: search,
            child: const Text('Tìm trong danh mục'),
          ),
          for (final f in choices)
            ListTile(
              title: Text(f.name),
              subtitle: Text(_preparation(f.source!.preparation)),
              onTap: () => choose(f),
            ),
        ],
      ],
    );
  }
}

String _preparation(String raw) => switch (raw) {
  'raw, boneless, skinless' => 'Thịt sống, bỏ xương và da',
  'cooked, roasted, boneless, skinless' => 'Nướng chín, bỏ xương và da',
  'cooked, hard-boiled' => 'Luộc chín',
  'cooked, unenriched, without salt' =>
    'Nấu chín, không bổ sung vi chất hay muối',
  'raw, peeled, ripe or slightly ripe' => 'Đã bóc vỏ, chín hoặc hơi chín',
  'as sold' => 'Theo sản phẩm đóng gói',
  _ => 'Xem nguồn dinh dưỡng trước khi lưu',
};

/// The preview service already verified every stored unit, the ingredient and
/// the source. Render the same catalog snapshot, without parsing raw text.
class _VerifiedMeal extends StatelessWidget {
  const _VerifiedMeal({required this.food, required this.input});
  final NutritionFood food;
  final FoodInput input;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final amounts = food.per100g.forGrams(input.grams);
    String amount(String key) => viNumber(amounts.values[key]!.decimal);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(food.name, style: theme.titleLarge),
        Text(_preparation(food.source!.preparation)),
        const SizedBox(height: 10),
        Text(
          '${viDay(input.day)} · ${mealName(input.meal)} · ${viNumber(input.grams.decimal)} g',
        ),
        const SizedBox(height: 10),
        Text('${amount("kcal")} kcal', style: theme.titleMedium),
        Text(
          'Chất đạm ${amount("protein")} g · Tinh bột và đường ${amount("carb")} g · Chất béo ${amount("fat")} g',
        ),
        FoodSourceDetails(food.source!),
      ],
    );
  }
}
