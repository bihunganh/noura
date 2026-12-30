import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrintSynchronously;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../application/draft_intent.dart';
import '../data/voice_transcription.dart';
import 'voice_food_input.dart';

// An opaque session handle only. No writer or review is created by dictation.
final draftSpeechSessionProvider = Provider<Object?>((_) => null);

class NaturalInput extends ConsumerStatefulWidget {
  const NaturalInput({
    super.key,
    required this.controller,
    required this.workout,
    required this.enabled,
    required this.onChanged,
    required this.onInterpret,
    this.showAction = true,
    this.previewSpeech = false,
    this.onSpeechPreview,
    this.workoutNames = const [],
  });
  final TextEditingController controller;
  final bool workout;
  final Iterable<String> workoutNames;
  final bool enabled;
  final VoidCallback onChanged;
  final ValueChanged<String> onInterpret;
  final bool showAction;
  final bool previewSpeech;
  final ValueChanged<String>? onSpeechPreview;

  @override
  ConsumerState<NaturalInput> createState() => _NaturalInputState();
}

class _NaturalInputState extends ConsumerState<NaturalInput>
    with WidgetsBindingObserver {
  static const _speech = bool.fromEnvironment('NOURA_M6_GROQ_VOICE');
  static _NaturalInputState? _owner;
  static const channel = FoodSpeechCapture.channel;
  final level = ValueNotifier<double>(0);
  int generation = 0;
  String? _original;
  Completer<void>? _upload;
  Uint8List? _wave;
  bool recording = false, ready = false, finishing = false;
  String? note;
  String? clarification;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller.addListener(_edited);
  }

  @override
  void didUpdateWidget(NaturalInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_edited);
      widget.controller.addListener(_edited);
    }
    if (!widget.enabled ||
        oldWidget.controller != widget.controller ||
        oldWidget.workout != widget.workout ||
        !widget.showAction) {
      _stop();
      clarification = null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!(ModalRoute.isCurrentOf(context) ?? true) && recording) _stop();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (recording &&
        (state == AppLifecycleState.paused ||
            state == AppLifecycleState.hidden ||
            state == AppLifecycleState.detached)) {
      setState(_stop);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_edited);
    WidgetsBinding.instance.removeObserver(this);
    _stop();
    level.dispose();
    super.dispose();
  }

  void _release() {
    if (identical(_owner, this)) {
      _owner = null;
      channel.setMethodCallHandler(null);
    }
    _clearAudio();
    recording = ready = finishing = false;
  }

  void _clearAudio() {
    final upload = _upload;
    if (upload != null && !upload.isCompleted) upload.complete();
    _upload = null;
    final wave = _wave;
    wave?.fillRange(0, wave.length, 0);
    _wave = null;
  }

  void _stop() {
    generation++;
    _original = null;
    if (recording && identical(_owner, this)) {
      unawaited(FoodSpeechCapture.cancel());
    }
    _release();
    note = null;
  }

  void _edited() {
    if (widget.controller.text.isEmpty) _original = null;
    if (recording && widget.controller.text.isNotEmpty) {
      _stop();
    }
  }

  Future<({String? text, String hint})> _transcribe(
    DraftTranscription transcribe,
    bool Function() current,
  ) async {
    Uint8List? wave;
    Timer? slow;
    String hint;
    final clock = Stopwatch()..start();
    var stage = DraftStage.wav;
    var outcome = DraftResult.failed;
    try {
      final received = await channel
          .invokeMethod<Uint8List>('captureDraftWav')
          .timeout(const Duration(seconds: 36));
      if (!current() || received == null || received.length > 640044) {
        throw VoiceIssue.unclear;
      }
      draftTiming(stage, clock, DraftResult.ok);
      wave = prepareDraftWave(received);
      _wave = wave;
      if (const bool.fromEnvironment('NOURA_M6_PROFILE_DEV')) {
        debugPrintSynchronously(
          'NOURA86 pcmBytes=${received.length - 44} sentPcmBytes=${wave.length - 44}',
        );
      }
      stage = DraftStage.wait;
      clock.reset();
      setState(() {
        finishing = true;
        note = 'Đang nhận dạng…';
      });
      final upload = _upload = Completer<void>();
      slow = Timer(const Duration(seconds: 6), () {
        if (current() && identical(_upload, upload)) {
          setState(
            () => note = 'Vẫn đang chờ dịch vụ. Bạn có thể hủy để nhập tay.',
          );
        }
      });
      // A cancelled transport may never resolve. Release the timer immediately
      // and ignore its eventual result, even if another turn is already open.
      final result = await Future.any<VoiceTranscript?>([
        transcribe(wave, workout: widget.workout, abort: upload.future),
        upload.future.then<VoiceTranscript?>((_) => null),
      ]).timeout(const Duration(seconds: 18));
      if (result == null || !current()) return (text: null, hint: '');
      outcome = DraftResult.ok;
      return (text: result.transcript, hint: '');
    } on PlatformException catch (e) {
      hint = e.code == 'unsupported'
          ? 'Không mở được micro.'
          : FoodSpeechCapture.errorHint(e.code, freeSpeech: true);
    } on VoiceIssue catch (issue) {
      outcome = DraftResult.rejected;
      hint = issue.hint;
    } on TimeoutException {
      outcome = DraftResult.localTimeout;
      if (stage == DraftStage.wav && current()) {
        unawaited(FoodSpeechCapture.cancel());
      }
      hint = stage == DraftStage.wav
          ? 'Micro chưa trả bản ghi. Hãy thử lại hoặc nhập tay.'
          : VoiceIssue.timeout.hint;
    } catch (_) {
      hint = VoiceIssue.unavailable.hint;
    } finally {
      slow?.cancel();
      draftTiming(stage, clock, current() ? outcome : DraftResult.cancelled);
      if (wave != null && identical(wave, _wave)) _clearAudio();
    }
    return (text: null, hint: hint);
  }

  Future<void> _listen() async {
    final ticket = ref.read(draftSpeechSessionProvider);
    if (!_speech ||
        ticket == null ||
        !widget.enabled ||
        _owner != null ||
        widget.controller.text.isNotEmpty ||
        !widget.showAction) {
      return;
    }
    final route = ModalRoute.of(context);
    final turn = ++generation;
    final transcribe = ref.read(draftTranscriptionProvider);
    bool valid() =>
        mounted &&
        turn == generation &&
        widget.enabled &&
        widget.showAction &&
        (route?.isCurrent ?? true) &&
        identical(ticket, ref.read(draftSpeechSessionProvider)) &&
        identical(transcribe, ref.read(draftTranscriptionProvider)) &&
        widget.controller.text.isEmpty;
    bool current() => valid() && identical(this, _owner);
    FocusScope.of(context).unfocus();
    if (transcribe == null || !valid()) return;
    _owner = this;
    level.value = 0;
    setState(() {
      recording = true;
      clarification = null;
      note = 'Đang chuẩn bị micro…';
    });
    channel.setMethodCallHandler((call) async {
      if (!current() || finishing) return;
      if (call.method == 'draftLevel' && ready) {
        final sample = call.arguments;
        if (sample is num && sample.isFinite) {
          level.value = sample.toDouble().clamp(0.0, 1.0);
        }
      }
      if (call.method == 'draftReady') {
        setState(() {
          ready = true;
          note = 'Đang nghe…';
        });
      }
    });
    final result = await _transcribe(transcribe, current);
    if (!mounted || turn != generation) return;
    final accept = current();
    setState(() {
      _release();
      note = accept && result.text == null ? result.hint : null;
    });
    if (accept && result.text != null) {
      final text = result.text!;
      _original = text;
      widget.controller.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
      widget.onChanged();
      if (mounted && widget.previewSpeech) _interpret(fromSpeech: true);
    }
  }

  Future<void> _finish() async {
    if (!recording || !ready || finishing) return;
    final turn = generation;
    setState(() {
      finishing = true;
      note = 'Đang nhận dạng…';
    });
    try {
      await channel.invokeMethod<void>('finishDraft');
    } catch (_) {
      if (mounted && recording && turn == generation) setState(_stop);
    }
  }

  // The speaker must confirm a possible time-of-day error. Never silently
  // reinterpret a negation as a logged meal or replace the original audio text.
  static final _lunch = RegExp(
    r'^chưa nay(?=\s+(?:thêm|ăn)\s+\d)',
    caseSensitive: false,
  );

  void _acceptLunch(String source) {
    if (recording || !widget.enabled || widget.controller.text != source) {
      return;
    }
    final updated = source.replaceFirst(_lunch, 'Trưa nay');
    widget.controller.value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(offset: updated.length),
    );
    setState(() {
      clarification = null;
      note = null;
    });
    widget.onChanged();
  }

  void _interpret({bool fromSpeech = false}) {
    if (recording || !widget.enabled) return;
    FocusScope.of(context).unfocus();
    final text = widget.controller.text.trim();
    final clock = Stopwatch()..start();
    final reason = !widget.workout && _lunch.hasMatch(text)
        ? "Hãy kiểm tra lại bữa ăn trước khi xem nháp."
        : draftClarification(
            text,
            workout: widget.workout,
            workoutNames: widget.workoutNames,
          );
    draftTiming(
      DraftStage.intent,
      clock,
      reason == null ? DraftResult.ok : DraftResult.rejected,
    );
    setState(() {
      note = null;
      clarification = reason;
    });
    if (reason == null) {
      final deliver = fromSpeech
          ? widget.onSpeechPreview ?? widget.onInterpret
          : widget.onInterpret;
      deliver(text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final prefix = widget.workout ? 'workout' : 'nutrition';
    final currentText = widget.controller.text;
    final empty = currentText.trim().isEmpty;
    final mic =
        _speech &&
        ref.watch(draftSpeechSessionProvider) != null &&
        ref.watch(draftTranscriptionProvider) != null;
    if (_speech) {
      ref.listen(draftTranscriptionProvider, (previous, next) {
        if (!identical(previous, next) && mounted) setState(_stop);
      });
      ref.listen(draftSpeechSessionProvider, (previous, next) {
        if (!identical(previous, next) && mounted) setState(_stop);
      });
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: Key('$prefix-draft-sentence'),
          enabled: widget.enabled,
          controller: widget.controller,
          minLines: 3,
          maxLines: 6,
          maxLength: 500,
          hintLocales: const [Locale('vi', 'VN')],
          enableIMEPersonalizedLearning: false,
          autocorrect: false,
          decoration: InputDecoration(
            labelText: widget.workout ? 'Mô tả buổi tập' : 'Mô tả bữa ăn',
            alignLabelWithHint: true,
            floatingLabelBehavior: FloatingLabelBehavior.always,
            hintText: widget.workout
                ? 'Hôm nay mình chống đẩy 3 hiệp, mỗi hiệp 12 lần'
                : 'Trưa nay mình ăn 150 g cơm trắng với 100 g ức gà',
            hintMaxLines: 4,
            counterText: '',
          ),
          onChanged: (_) {
            setState(() {
              clarification = null;
              note = null;
            });
            widget.onChanged();
          },
        ),
        if (mic &&
            widget.showAction &&
            (widget.controller.text.isEmpty || recording)) ...[
          const SizedBox(height: 10),
          if (!recording) ...[
            Text(
              'Bấm ghi là đồng ý gửi âm thanh để nhận dạng trực tuyến khi bấm Xong hoặc hết 20 giây. Bạn có thể nhập tay.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 6),
          ],
          if (ready && !finishing) ...[
            RepaintBoundary(
              child: ValueListenableBuilder<double>(
                valueListenable: level,
                builder: (context, value, _) => ExcludeSemantics(
                  child: LinearProgressIndicator(
                    key: const Key('voice-real-level'),
                    value: value,
                    color: theme.colorScheme.primary,
                    minHeight: 6,
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
          if (recording)
            Wrap(
              spacing: 10,
              children: [
                FilledButton.icon(
                  onPressed: ready && !finishing ? _finish : null,
                  icon: const Icon(Icons.stop_rounded),
                  label: const Text('Xong'),
                ),
                TextButton(
                  onPressed: () => setState(_stop),
                  child: Text(finishing ? 'Hủy nhận dạng' : 'Hủy ghi âm'),
                ),
              ],
            )
          else
            OutlinedButton.icon(
              key: Key('$prefix-draft-mic'),
              icon: const Icon(Icons.mic_none_rounded),
              label: const Text('Ghi bằng giọng nói'),
              onPressed: widget.enabled ? _listen : null,
            ),
        ],
        if (finishing)
          const LinearProgressIndicator(semanticsLabel: 'Đang nhận dạng'),
        if (widget.enabled &&
            widget.showAction &&
            !widget.workout &&
            !recording &&
            _lunch.hasMatch(currentText))
          OutlinedButton(
            key: const Key('draft-correct-lunch'),
            onPressed: () => _acceptLunch(currentText),
            child: const Text('Sửa “Chưa nay” thành “Trưa nay”'),
          ),
        if (_original != null && !empty && _original != widget.controller.text)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Câu nhận dạng ban đầu'),
            children: [Text(_original!)],
          ),
        if (note case final message?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(liveRegion: true, child: Text(message)),
          ),
        if (clarification case final reason?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                reason,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
          ),
        if (widget.showAction && !recording) ...[
          const SizedBox(height: 12),
          FilledButton.icon(
            key: Key('$prefix-draft-parse'),
            onPressed: !widget.enabled || empty ? null : _interpret,
            icon: const Icon(Icons.auto_awesome_rounded, size: 19),
            label: const Text('Xem bản nháp'),
          ),
        ],
      ],
    );
  }
}
