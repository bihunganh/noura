import 'dart:async';
import 'package:flutter/material.dart';
import '../../nutrition_diary/domain/meal_names.dart';
import 'package:flutter/services.dart';
import '../../../core/vi_format.dart';
import '../application/voice_food.dart';
import '../domain/assistant_scope.dart';
import '../domain/assistant_action.dart';
import 'food_action_panel.dart';

/// The restricted, on-device pilot returns text only.
class FoodPrefill {
  FoodPrefill(this._text);
  String _text;
  String take() {
    final text = _text;
    _text = '';
    return text;
  }
}

class VoiceFoodInput extends StatefulWidget {
  const VoiceFoodInput({
    super.key,
    required AssistantScope this.scope,
    this.prefill,
    this.allowSpeech = true,
    this.limitedPreview = false,
  });
  final FoodPrefill? prefill;
  final bool allowSpeech;
  final bool limitedPreview;
  const VoiceFoodInput.checkOnly({super.key})
    : scope = null,
      prefill = null,
      limitedPreview = false,
      allowSpeech = true;
  final AssistantScope? scope;
  bool get current => scope?.current ?? true;
  @override
  State<VoiceFoodInput> createState() => _VoiceFoodInputState();
}

class _VoiceFoodInputState extends State<VoiceFoodInput>
    with WidgetsBindingObserver {
  final editor = TextEditingController();
  FoodInput? draft;
  List<String> alternatives = const [];

  void pick(String text) {
    if (listening || !widget.current || !alternatives.contains(text)) return;
    setState(() {
      editor.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );

      draft = null;
      message = 'Kiểm tra lại lượng, món, bữa và ngày trước khi phân tích.';
    });
  }

  int generation = 0;
  bool listening = false;
  String message = '';
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.current) {
      editor.text = widget.prefill?.take() ?? '';
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    cancel();
    editor.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      setState(cancel);
    }
  }

  void cancel() {
    draft = null;

    alternatives = const [];
    generation++;
    if (listening) {
      unawaited(FoodSpeechCapture.cancel());
    }
    listening = false;
    message = '';
    editor.clear();
  }

  Future<void> listen() async {
    if (!widget.allowSpeech || listening || !widget.current) return;
    draft = null;

    alternatives = const [];
    final ticket = ++generation;
    setState(() {
      editor.clear();
      listening = true;
      message = 'Đang kiểm tra mic và nghe một câu…';
    });
    final result = await FoodSpeechCapture.listen(
      () => mounted && ticket == generation && widget.current,
    );
    if (!mounted || ticket != generation || !widget.current) return;
    final (:choices, :hint) = result;
    setState(() {
      listening = false;
      if (choices.isNotEmpty) {
        alternatives = List.unmodifiable(choices);
        editor.text = alternatives.first;
        message = 'Kiểm tra và sửa lời nói trước khi phân tích.';
      } else {
        message = hint;
      }
    });
  }

  void analyze() {
    if (!widget.current) return;
    alternatives = const [];
    final parsed = FoodTranscript.parse(editor.text, DateTime.now()),
        v = parsed.input;
    draft = v;

    setState(
      () => message = v == null
          ? parsed.message
          : '${v.query} · ${viNumber(v.grams.decimal)} g · ${viDay(v.day)} · ${mealName(v.meal)}\n${parsed.message} Chưa ghi nhật ký.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final digits = alternatives.isEmpty
        ? null
        : FoodTranscript.digitSuggestion(editor.text, DateTime.now());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!widget.allowSpeech || widget.limitedPreview)
          const Text(
            'Mỗi lần chọn món sẽ có bản xem trước. Tối đa 10 lần trong 60 giây.',
          ),
        if (widget.allowSpeech) ...[
          const Text('Nhận giọng nói trên máy. NOURA không lưu âm thanh.'),
          const Text(
            'Mic thử nghiệm có thể nghe sai. Kiểm tra lại món, lượng, bữa và ngày.',
          ),
          OutlinedButton.icon(
            onPressed: listening ? () => setState(cancel) : listen,
            icon: Icon(listening ? Icons.stop : Icons.mic_none),
            label: Text(listening ? 'Dừng và hủy' : 'Nói một món ăn'),
          ),
        ],
        TextField(
          controller: editor,
          enabled: !listening,
          maxLength: 500,
          maxLines: 2,
          hintLocales: const [Locale('vi', 'VN')],
          enableIMEPersonalizedLearning: false,
          autocorrect: false,
          onChanged: (_) => setState(() {
            draft = null;
            alternatives = const [];

            message = '';
          }),
          decoration: InputDecoration(
            labelText: widget.allowSpeech
                ? 'Lời nói hoặc nhập tay'
                : 'Món ăn, số gam và bữa',
          ),
        ),
        if (digits != null) ...[
          const Text('Cùng câu với số viết bằng chữ số'),
          Text(digits),
          TextButton(
            onPressed: () {
              if (!widget.current || listening) return;
              setState(() {
                editor.value = TextEditingValue(
                  text: digits,
                  selection: TextSelection.collapsed(offset: digits.length),
                );
                draft = null;

                message =
                    'Đã đổi cách hiển thị số. Kiểm tra lại trước khi phân tích.';
              });
            },
            child: const Text('Dùng chữ số'),
          ),
        ],
        if (alternatives.any((s) => s != editor.text)) ...[
          const Text('Bạn vừa nói câu nào?'),
          for (final text in alternatives)
            if (text != editor.text)
              OutlinedButton(onPressed: () => pick(text), child: Text(text)),
        ],
        TextButton(
          onPressed: listening ? null : () => analyze(),
          child: const Text('Phân tích câu đã sửa'),
        ),
        if (message.isNotEmpty) Text(message),
        if (widget.scope != null && draft != null)
          FoodActionPanel(
            key: ObjectKey(draft),
            scope: widget.scope!,
            input: draft!,
          ),
        TextButton(
          onPressed: () => setState(cancel),
          child: Text(widget.allowSpeech ? 'Xóa lời nói' : 'Xóa nội dung'),
        ),
      ],
    );
  }
}

/// Both editors share the same bounded native capture and result validation.
abstract final class FoodSpeechCapture {
  static const channel = MethodChannel('noura/m5/speech');
  static String errorHint(String code, {required bool freeSpeech}) =>
      switch (code) {
        'mic_no_frames' => 'Mic chưa gửi âm thanh. Hãy thử lại.',
        'mic_silent' => 'Mic chỉ nhận im lặng. Hãy thử lại.',
        'timeout' =>
          'Đã hết thời gian chờ mic. Bạn có thể thử lại hoặc nhập tay.',
        'no_result' when freeSpeech =>
          'Chưa nhận ra lời nói. Đợi “Đang nghe” rồi nói một câu ngắn.',
        'permission' =>
          'Chưa có quyền mic. Bạn có thể nhập tay hoặc kiểm tra Cài đặt.',
        'granted' => 'Đã cấp quyền. Bấm mic lần nữa để nói.',
        'language' || 'unsupported' =>
          'Chưa xác minh được tiếng Việt trên máy. Hãy nhập tay.',
        _ => 'Không nhận được lời nói. Hãy nhập tay.',
      };

  static Future<void> cancel() async {
    try {
      await channel.invokeMethod<void>('cancel');
    } catch (_) {
      /* No channel on unsupported hosts. */
    }
  }

  static Future<({Set<String> choices, String hint})> listen(
    bool Function() current, {
    bool freeSpeech = false,
  }) async {
    Object? value;
    var hint = 'Không nhận được lời nói. Hãy nhập tay.';
    try {
      value = await channel
          .invokeMethod<Object?>(freeSpeech ? 'listenDraft' : 'listen')
          .timeout(Duration(seconds: freeSpeech ? 36 : 20));
    } on PlatformException catch (e) {
      hint = errorHint(e.code, freeSpeech: freeSpeech);
    } catch (_) {
      if (current()) {
        await cancel();
      }
    }
    if (!current()) return (choices: <String>{}, hint: '');
    final raw = value is List ? value : [value];
    final choices = <String>{};
    if (raw.isNotEmpty &&
        raw.length <= 3 &&
        raw.every(
          (e) => e is String && e.trim().isNotEmpty && e.length <= 500,
        )) {
      for (final item in raw) {
        choices.add((item as String).trim());
      }
    }
    return (choices: choices, hint: hint);
  }
}
