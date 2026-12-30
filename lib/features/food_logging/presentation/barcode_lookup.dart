import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/application/auth_controller.dart';
import '../../auth/domain/auth_models.dart';
import '../data/sqlite_shortcut_book.dart';
import '../domain/barcode_shortcut.dart';
import '../domain/private_food.dart';
import '../domain/retail_catalog.dart';
import 'retail_photo.dart';
import '../../../core/widgets/noura_wrap_text.dart';
import '../domain/food_diary.dart';
import '../data/private_food_gateway.dart';
import '../../assistant/application/review_assistant.dart' show foldVietnamese;
import '../../nutrition_diary/application/nutrition_add_controller.dart';
import '../../nutrition_diary/application/nutrition_diary_controller.dart';
import '../../nutrition_diary/domain/nutrition_food.dart';
import '../../nutrition_diary/presentation/m6_1f_food_detail.dart';

class BarcodeLookup extends ConsumerStatefulWidget {
  const BarcodeLookup({
    super.key,
    required this.initial,
    required this.onExit,
    this.returnToAssistant = false,
    required this.onFind,
    this.onCreate,
    this.onProduct,
  });
  final ValueChanged<NutritionFood>? onProduct;
  final String initial;
  final VoidCallback onExit;
  final bool returnToAssistant;
  final ValueChanged<String> onFind;
  final ValueChanged<String>? onCreate;
  @override
  ConsumerState<BarcodeLookup> createState() => _BarcodeLookupState();
}

class _BarcodeLookupState extends ConsumerState<BarcodeLookup> {
  late final code = TextEditingController(text: widget.initial);
  final word = TextEditingController();
  String? loadedKey, saved, message;
  bool busy = false;
  @override
  void dispose() {
    code.dispose();
    word.dispose();
    super.dispose();
  }

  String? get currentKey {
    final auth = ref.read(authControllerProvider).session;
    final user = auth.userId;
    if (user == null ||
        auth.status != AuthStatus.signedInComplete ||
        ref.read(authenticationGatewayProvider).currentSession?.userId !=
            user ||
        canonicalGtin(code.text) == null) {
      return null;
    }
    return shortcutKey(user, code.text);
  }

  Future<void> _scan() async {
    if (busy) return;
    final auth = ref.read(authControllerProvider).session;
    bool current() =>
        mounted &&
        identical(auth, ref.read(authControllerProvider).session) &&
        auth.status == AuthStatus.signedInComplete &&
        auth.userId != null &&
        ref.read(authenticationGatewayProvider).currentSession?.userId ==
            auth.userId;
    if (!current()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final value = await const MethodChannel(
        'noura/barcode',
      ).invokeMethod<String>('scan');
      if (!current() || value == null) return;
      setState(() {
        loadedKey = null;
        saved = null;
        word.clear();
        code.text = value;
        if (canonicalGtin(value) == null) {
          message = 'Không nhận ra mã sản phẩm. Bạn có thể nhập tay.';
        }
      });
    } on PlatformException catch (e) {
      if (current()) {
        setState(
          () => message = e.code == 'denied'
              ? 'Chưa có quyền dùng camera. Hãy nhập mã bên dưới.'
              : 'Chưa quét được mã. Hãy thử lại hoặc nhập tay.',
        );
      }
    } catch (_) {
      if (current()) {
        setState(() => message = 'Không mở được camera. Bạn có thể nhập tay.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
    if (current() && currentKey != null) await _act(_Step.lookup);
  }

  Future<void> _act(_Step action) async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    final key = currentKey;
    final name = shortcutKeyword(word.text);
    if (key == null) {
      setState(() => message = 'Kiểm tra lại dãy số in dưới mã vạch.');
      return;
    }
    if (action != _Step.lookup && key != loadedKey) return;
    if (action == _Step.save && name == null) {
      setState(() => message = 'Nhập tên món, ví dụ “dầu ô liu”.');
      return;
    }
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final book = ref.read(shortcutBookProvider);
      String? found;
      switch (action) {
        case _Step.lookup:
          found = await book.read(key);
        case _Step.save:
          await book.save(key, name!);
          found = name;
        case _Step.remove:
          await book.forget(key);
      }
      if (!mounted || currentKey != key) return;
      setState(() {
        saved = found;
        loadedKey = key;
        word.text = found ?? '';
        message = switch (action) {
          _Step.lookup => null,
          _Step.save => 'Đã lưu lối tắt trên máy này.',
          _Step.remove => 'Đã gỡ lối tắt.',
        };
      });
    } catch (_) {
      if (mounted && currentKey == key) {
        setState(() {
          if (action == _Step.lookup) {
            loadedKey = key;
            saved = null;
            word.clear();
          }
          message = 'Chưa mở được lối tắt cá nhân.';
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _useProduct(PrivateFood item) async {
    final key = loadedKey;
    final session = ref.read(authControllerProvider).session;
    final owner = session.userId;
    final port = ref.read(privateFoodPortProvider);
    final gateway = ref.read(nutritionFoodGatewayProvider);
    final generation = ref.read(nutritionAddControllerProvider).generation;
    bool active() =>
        mounted &&
        key == loadedKey &&
        currentKey == key &&
        identical(ref.read(authControllerProvider).session, session) &&
        generation == ref.read(nutritionAddControllerProvider).generation;
    if (busy ||
        key == null ||
        owner == null ||
        port == null ||
        gateway == null ||
        !active() ||
        canonicalGtin(code.text) != canonicalGtin(item.code)) {
      return;
    }
    setState(() {
      busy = true;
      message = null;
    });
    final limit = ref.read(nutritionDiaryTimeoutProvider);
    bool sent = false;
    try {
      // Preserve edits made to an existing private label. A substring match
      // alone is never enough to select a food or overwrite a declaration.
      final hits = await gateway
          .search(ownerId: owner, query: item.code, offset: 0)
          .timeout(limit);
      if (!active()) return;
      String id, name;
      if (hits.isEmpty) {
        sent = true;
        id = await port.save(owner, item).timeout(limit);
        if (!active()) return;
        ref.invalidate(ownedFoodListProvider(generation));
        name = item.name;
      } else {
        if (hits.length != 1 || hits.single.kind != 'user') {
          widget.onFind(item.code);
          return;
        }
        final hit = hits.single;
        final own = await port
            .read(owner, (
              id: hit.id,
              label: hit.portionLabel ?? '',
              grams: hit.portionGrams?.decimal ?? '100',
            ))
            .timeout(limit);
        if (!active()) return;
        if (own.id != hit.id ||
            canonicalGtin(own.code) != canonicalGtin(item.code)) {
          widget.onFind(item.code);
          return;
        }
        id = hit.id;
        name = hit.name;
      }
      final result = await ref
          .read(nutritionAddControllerProvider.notifier)
          .resolveShelfFood(generation, (
            identity: 'user:$id',
            name: name,
            favorite: false,
            recent: 0,
          ), stillSelected: active);
      if (!active()) return;
      if (result == null) throw StateError('Chưa tải được món.');
      widget.onProduct?.call(result);
    } catch (_) {
      if (active()) {
        setState(
          () => message = sent
              ? 'Chưa xác nhận được món. Kiểm tra Món của tôi trước khi thử lại.'
              : 'Chưa mở được món. Hãy kiểm tra kết nối.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _preview(PrivateFood item) {
    final weight = item.label.isNotEmpty ? ' · ${item.grams} g' : '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            RetailPhoto(item.code, size: 88, expandable: true),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  NouraWrapText(
                    item.name,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  if (!RetailPhoto.exact(item.code))
                    Text(
                      'Ảnh minh họa',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        M61fNutritionCard(
          nutrition: item.values.forGrams(FoodAmount.grams(item.grams)),
          summary: weight.isEmpty
              ? 'Dinh dưỡng · 100 g'
              : 'Cả sản phẩm · ${item.grams} g',
        ),
        if (widget.onProduct != null &&
            ref.watch(privateFoodPortProvider) != null) ...[
          const SizedBox(height: 10),
          FilledButton.icon(
            key: const Key('retail-use'),
            onPressed: busy ? null : () => _useProduct(item),
            icon: const Icon(Icons.restaurant_rounded),
            label: const Text(
              'Lưu vào món riêng và chọn lượng',
              textAlign: TextAlign.center,
            ),
          ),
        ],
        const SizedBox(height: 8),
        Text(
          'Open Food Facts · ODbL 1.0',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 10),
      ],
    );
  }

  Future<void> _browse() async {
    final products = ref.read(retailCatalogProvider).asData?.value;
    if (products == null || busy) return;
    final session = ref.read(authControllerProvider).session;
    var filter = '';
    final pick = await showModalBottomSheet<PrivateFood>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          final hits = products.values
              .where(
                (p) =>
                    foldVietnamese(p.name).contains(filter) ||
                    p.code.contains(filter),
              )
              .toList();
          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(ctx).bottom,
            ),
            child: FractionallySizedBox(
              heightFactor: .82,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: TextField(
                      key: const Key('retail-filter'),
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Tên món hoặc mã vạch',
                      ),
                      onChanged: (v) =>
                          update(() => filter = foldVietnamese(v.trim())),
                    ),
                  ),
                  if (hits.isEmpty) const Text('Chưa có sản phẩm phù hợp.'),
                  Expanded(
                    child: ListView.builder(
                      key: ValueKey(filter),
                      itemCount: hits.length,
                      itemBuilder: (ctx, i) {
                        final p = hits[i];
                        return ListTile(
                          leading: RetailPhoto(p.code, size: 48),
                          title: NouraWrapText(p.name),
                          subtitle: Text(p.code),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => Navigator.pop(ctx, p),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (!mounted ||
        pick == null ||
        !identical(session, ref.read(authControllerProvider).session)) {
      return;
    }
    setState(() {
      loadedKey = null;
      saved = null;
      word.clear();
      message = null;
      code.text = pick.code;
    });
    await _act(_Step.lookup);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final catalog = ref.watch(retailCatalogProvider);
    final items = catalog.asData?.value;
    final product =
        loadedKey != null && loadedKey == currentKey && items != null
        ? items[canonicalGtin(code.text)]
        : null;
    return PopScope<void>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !busy) widget.onExit();
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('barcode-back'),
              onPressed: busy ? null : widget.onExit,
              icon: const Icon(Icons.arrow_back),
              label: Text(
                widget.returnToAssistant ? 'Về Trợ lý' : 'Tìm theo tên',
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text('Quét mã vạch', style: t.headlineSmall),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: const Key('barcode-scan'),
            onPressed: busy ? null : _scan,
            icon: const Icon(Icons.qr_code_scanner),
            label: Text(
              product == null ? 'Quét bằng camera' : 'Quét sản phẩm khác',
            ),
          ),
          const SizedBox(height: 18),
          TextField(
            key: const Key('barcode-digits'),
            controller: code,
            enabled: !busy,
            keyboardType: TextInputType.number,
            autocorrect: false,
            enableSuggestions: false,
            maxLength: 24,
            decoration: const InputDecoration(
              labelText: 'Số dưới mã vạch',
              prefixIcon: Icon(Icons.view_week_outlined),
              helperText: '8, 12, 13 hoặc 14 chữ số',
              counterText: '',
            ),
            onChanged: (_) {
              setState(() {
                loadedKey = null;
                saved = null;
                word.clear();
                message = null;
              });
            },
            onSubmitted: (_) => _act(_Step.lookup),
          ),
          const SizedBox(height: 14),
          if (busy) const LinearProgressIndicator(),
          if (product != null) _preview(product),
          if (loadedKey != null && catalog.isLoading)
            const LinearProgressIndicator(),
          if (catalog.hasError)
            TextButton(
              onPressed: busy
                  ? null
                  : () => ref.invalidate(retailCatalogProvider),
              child: const Text('Tải lại danh mục'),
            ),
          if (loadedKey != null &&
              items != null &&
              product == null &&
              saved == null &&
              message == null)
            const Text('Mã này chưa có trong danh mục.'),
          if (message != null)
            Semantics(
              liveRegion: true,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(message!),
              ),
            ),
          if (loadedKey != null && product == null)
            FilledButton(
              key: const Key('barcode-search-own'),
              onPressed: busy
                  ? null
                  : () {
                      if (currentKey == loadedKey) {
                        widget.onFind(code.text.trim().replaceAll(' ', ''));
                      }
                    },
              child: const Text('Tìm mã trong món riêng và danh mục'),
            ),
          if (loadedKey == null)
            FilledButton(
              key: const Key('barcode-lookup'),
              onPressed: busy ? null : () => _act(_Step.lookup),
              child: const Text('Tra mã'),
            )
          else if (saved == null && product == null) ...[
            if (widget.onCreate != null) ...[
              TextButton(
                key: const Key('barcode-create'),
                onPressed: busy
                    ? null
                    : () => widget.onCreate!(
                        code.text.trim().replaceAll(' ', ''),
                      ),
                child: const Text('Tạo món riêng từ nhãn'),
              ),
              const Divider(),
              const Text('Hoặc gắn mã với món đã có'),
            ],
            TextField(
              key: const Key('barcode-name'),
              controller: word,
              enabled: !busy,
              maxLength: 80,
              decoration: const InputDecoration(
                labelText: 'Tên món để tìm',
                hintText: 'Ví dụ, dầu ô liu',
              ),
            ),
            FilledButton(
              key: const Key('barcode-save'),
              onPressed: busy ? null : () => _act(_Step.save),
              child: const Text('Lưu lối tắt'),
            ),
          ] else if (saved != null) ...[
            Card.filled(
              child: ListTile(
                leading: const Icon(Icons.bookmark_outline),
                title: Text(saved!),
                subtitle: const Text('Tên món bạn đã gắn'),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const Key('barcode-find'),
              onPressed: busy
                  ? null
                  : () {
                      if (loadedKey == currentKey && saved != null) {
                        widget.onFind(saved!);
                      }
                    },
              icon: const Icon(Icons.search),
              label: const Text('Tìm món này'),
            ),
            TextButton(
              key: const Key('barcode-forget'),
              onPressed: busy ? null : () => _act(_Step.remove),
              child: const Text('Gỡ lối tắt'),
            ),
          ],
          const SizedBox(height: 14),
          if (items != null)
            TextButton.icon(
              key: const Key('retail-list'),
              onPressed: busy ? null : _browse,
              icon: const Icon(Icons.inventory_2_outlined),
              label: Text('Xem ${items.length} sản phẩm'),
            ),
        ],
      ),
    );
  }
}

enum _Step { lookup, save, remove }
