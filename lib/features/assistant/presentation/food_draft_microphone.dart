import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'food_action_panel.dart';
import 'voice_food_input.dart';

/// Speech only fills an editable field. A change of session, route or draft
/// invalidates the callback. Neither search nor a write is triggered here.
class FoodDraftMicrophone extends ConsumerStatefulWidget {
  const FoodDraftMicrophone({
    super.key,
    required this.enabled,
    required this.onTranscript,
  });
  final bool enabled;
  final ValueChanged<String> onTranscript;
  @override
  ConsumerState<FoodDraftMicrophone> createState() =>
      _FoodDraftMicrophoneState();
}

class _FoodDraftMicrophoneState extends ConsumerState<FoodDraftMicrophone>
    with WidgetsBindingObserver {
  static const available = bool.fromEnvironment('NOURA_M5_VOSK_FOOD');
  int generation = 0;
  bool active = false;
  String? hint;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didUpdateWidget(FoodDraftMicrophone oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && oldWidget.enabled) stop();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      setState(stop);
    }
  }

  void stop() {
    generation++;
    hint = null;
    if (active) unawaited(FoodSpeechCapture.cancel());
    active = false;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    stop();
    super.dispose();
  }

  Future<void> start() async {
    final factory = ref.read(foodProofFactoryProvider);
    if (!available || !widget.enabled || active || factory == null) return;
    final ticket = ++generation;
    final route = ModalRoute.of(context);
    bool current() =>
        mounted &&
        generation == ticket &&
        widget.enabled &&
        (route?.isCurrent ?? true) &&
        identical(factory, ref.read(foodProofFactoryProvider));
    if (!current()) return;
    setState(() {
      active = true;
      hint = 'Đang nghe…';
    });
    final result = await FoodSpeechCapture.listen(current);
    if (!mounted || generation != ticket) return;
    final accept = current();
    setState(() {
      active = false;
      hint = !accept
          ? null
          : result.choices.isEmpty
          ? result.hint
          : 'Bạn có thể sửa lời vừa nói trước khi tìm món.';
    });
    if (accept && result.choices.isNotEmpty) {
      widget.onTranscript(result.choices.first);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!available) return const SizedBox.shrink();
    ref.listen(foodProofFactoryProvider, (previous, next) {
      if (!identical(previous, next) && mounted) setState(stop);
    });
    if (ref.watch(foodProofFactoryProvider) == null) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton.icon(
          onPressed: active
              ? () => setState(stop)
              : widget.enabled
              ? start
              : null,
          icon: Icon(active ? Icons.stop_rounded : Icons.mic_none_rounded),
          label: Text(active ? 'Dừng và hủy' : 'Nói một món ăn'),
        ),
        Text(
          hint ?? 'Thử nghiệm · Nhận giọng nói trên máy, không lưu âm thanh.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}
