// QA only. No import from lib/, no live microphone, no writer and no API key.
import 'dart:async';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

typedef SamplePost = Future<({int status, Object? body})> Function(Uint8List);
typedef Preview = ({String? text, String? hint});

/// The caller supplies the in-memory, already authenticated DEV client.
/// Never accept a server URL from the audio or from a provider response.
SamplePost authenticatedSamplePost(SupabaseClient client) {
  final session = client.auth.currentSession;
  return (bytes) async {
    if (session == null ||
        !identical(client.auth.currentSession, session) ||
        client.rest.url != 'https://wuhxwgbhioooibquvbrt.supabase.co/rest/v1') {
      return (status: 401, body: null);
    }
    try {
      final response = await client.functions.invoke(
        'noura-assistant',
        headers: {
          'Authorization': 'Bearer ${session.accessToken}',
          'Content-Type': 'audio/wav',
          'x-noura-voice': 'synthetic-v1',
        },
        body: bytes,
      );
      if (!identical(client.auth.currentSession, session)) {
        return (status: 401, body: null);
      }
      return (status: response.status, body: response.data);
    } on FunctionException catch (error) {
      return (status: error.status, body: null);
    }
  };
}

/// An operator must separately approve the exact synthetic sample. The
/// server checks its own independent list. Never substitute the local ASR text.
Future<Preview> previewSample({
  required Uint8List synthetic,
  required String approvedDigest,
  required bool consent,
  required bool workout,
  required bool Function() current,
  required SamplePost send,
}) async {
  const denied = (text: null, hint: 'Chưa cho phép gửi mẫu.');
  const invalid = (
    text: null,
    hint: 'Chưa nhận diện được. Bạn có thể nhập tay.',
  );
  if (!current() ||
      !consent ||
      synthetic.length < 8044 ||
      synthetic.length > 640044 ||
      sha256.convert(synthetic).toString() != approvedDigest) {
    return denied;
  }
  final copy = Uint8List.fromList(synthetic);
  try {
    final response = await send(copy).timeout(const Duration(seconds: 18));
    if (!current()) return denied;
    switch (response.status) {
      case 401:
      case 403:
        return denied;
      case 429:
        return (
          text: null,
          hint: 'Đã hết lượt nhận diện. Bạn có thể nhập tay.',
        );
      case 422:
        return (text: null, hint: 'Chưa nghe rõ. Thử lại nhé.');
      case 200:
        break;
      default:
        return (
          text: null,
          hint: 'Dịch vụ tạm gián đoạn. Bạn có thể nhập tay.',
        );
    }
    final body = response.body;
    if (body is! Map<String, dynamic> ||
        body['version'] != 1 ||
        body.length != 7 ||
        !body.keys.toSet().containsAll([
          'version',
          'transcript',
          'intent',
          'items',
          'meal',
          'date_reference',
          'needs_clarification',
        ]) ||
        body['intent'] != (workout ? 'log_workout' : 'log_food') ||
        ![null, 'today', 'yesterday'].contains(body['date_reference']) ||
        !(workout ? [null] : [null, 'breakfast', 'lunch', 'dinner', 'snack'])
            .contains(body['meal'])) {
      return invalid;
    }
    final rows = body['items'],
        text = body['transcript'],
        missing = body['needs_clarification'];
    if (rows is! List ||
        rows.isEmpty ||
        rows.length > 8 ||
        missing is! List ||
        text is! String ||
        text.trim().isEmpty ||
        text.length > 500 ||
        text.contains(RegExp(r'[\x00-\x1f]'))) {
      return invalid;
    }
    const fields = {
      'spoken_name',
      'quantity',
      'unit',
      'sets',
      'reps',
      'weight_kg',
      'load_mode',
    };
    if (rows.any(
          (r) =>
              r is! Map<String, dynamic> ||
              r.length != fields.length ||
              !r.keys.toSet().containsAll(fields),
        ) ||
        !{'meal', 'intent', 'date_reference', ...fields}.containsAll(missing)) {
      return invalid;
    }
    // Only editable text can cross this boundary. Structured values never
    // override the user's text, selected date, exercise, food, or load.
    return (
      text: text.trim(),
      hint: missing.isEmpty ? null : 'Bổ sung thông tin trước khi xem lại.',
    );
  } on Exception {
    return (text: null, hint: 'Không kết nối được. Bạn có thể nhập tay.');
  } finally {
    copy.fillRange(0, copy.length, 0);
  }
}
