import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Closed unless the DEV host has verified this session. A transcript is not
/// a domain command. Parsing and confirmation stay in the existing editors.
typedef VoiceTranscript = ({String transcript, String model});
typedef DraftTranscription =
    Future<VoiceTranscript> Function(
      Uint8List wave, {
      required bool workout,
      required Future<void> abort,
    });

final draftTranscriptionProvider = Provider<DraftTranscription?>((_) => null);

enum VoiceIssue implements Exception {
  unclear('Chưa nghe rõ. Bạn có thể nói lại hoặc nhập tay.'),
  offline('Không có mạng. Thử lại hoặc nhập tay.'),
  quota('Đã hết lượt nhận dạng. Hãy nhập tay.'),
  session('Phiên đăng nhập đã thay đổi. Hãy kiểm tra lại tài khoản.'),
  denied('Chưa thể nhận dạng. Hãy kiểm tra hồ sơ.'),
  timeout('Nhận dạng quá lâu. Thử lại hoặc nhập tay.'),
  unavailable('Chưa thể nhận dạng. Thử lại hoặc nhập tay.');

  const VoiceIssue(this.hint);
  final String hint;
}

VoiceTranscript readVoiceTranscript(Object? data) {
  if (data is! Map ||
      data.length != 3 ||
      data['version'] is! int ||
      data['version'] != 1) {
    throw VoiceIssue.unavailable;
  }
  final text = data['transcript'], model = data['model'];
  if (model is! String ||
      !const {'whisper-large-v3', 'whisper-large-v3-turbo'}.contains(model)) {
    throw VoiceIssue.unavailable;
  }
  if (text is! String ||
      text.trim().isEmpty ||
      text.length > 500 ||
      RegExp(r'[\x00-\x1f\x7f]').hasMatch(text)) {
    throw VoiceIssue.unclear;
  }
  return (transcript: text, model: model);
}

/// Reject malformed captures and obvious silence locally before upload.
/// Only the fixed PCM header used by the recorder is accepted, no metadata.
void validateDraftWave(Uint8List bytes) {
  if (bytes.length < 8044 || bytes.length > 640044 || bytes.length.isOdd) {
    throw VoiceIssue.unclear;
  }
  final data = ByteData.sublistView(bytes);
  int u32(int i) => data.getUint32(i, Endian.little);
  if (u32(0) != 0x46464952 ||
      u32(4) != bytes.length - 8 ||
      u32(8) != 0x45564157 ||
      u32(12) != 0x20746d66 ||
      u32(16) != 16 ||
      u32(20) != 0x00010001 ||
      u32(24) != 16000 ||
      u32(28) != 32000 ||
      u32(32) != 0x00100002 ||
      u32(36) != 0x61746164 ||
      u32(40) != bytes.length - 44) {
    throw VoiceIssue.unclear;
  }
  for (int i = 44; i < bytes.length; i += 2) {
    if (data.getInt16(i, Endian.little).abs() >= 64) return;
  }
  throw VoiceIssue.unclear;
}

DraftTranscription edgeTranscription(
  SupabaseClient client,
  bool Function() current,
) {
  final session = client.auth.currentSession;
  bool active() =>
      current() &&
      session != null &&
      identical(client.auth.currentSession, session);
  return (bytes, {required workout, required abort}) async {
    if (!active()) throw VoiceIssue.session;
    validateDraftWave(bytes);
    try {
      final response = await client.functions.invoke(
        'noura-assistant',
        headers: {
          'Authorization': 'Bearer ${session!.accessToken}',
          'Content-Type': 'audio/wav',
          'x-noura-voice': workout ? 'workout-v1' : 'food-v1',
        },
        body: bytes,
        abortSignal: abort,
      );
      if (!active()) throw VoiceIssue.session;
      if (response.status != 200) throw VoiceIssue.unavailable;
      return readVoiceTranscript(response.data);
    } on FunctionException catch (e) {
      throw switch (e.status) {
        0 => VoiceIssue.offline,
        401 => VoiceIssue.session,
        403 => VoiceIssue.denied,
        422 => VoiceIssue.unclear,
        429 => VoiceIssue.quota,
        408 || 504 => VoiceIssue.timeout,
        _ => VoiceIssue.unavailable,
      };
    } on VoiceIssue {
      rethrow;
    } catch (_) {
      throw VoiceIssue.unavailable;
    }
  };
}
