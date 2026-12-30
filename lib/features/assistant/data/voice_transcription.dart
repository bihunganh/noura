import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrintSynchronously;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// DEV diagnostics accept no free text, identifiers, bytes or exception objects.
enum DraftStage { wav, http, wait, intent, food, workout }

enum DraftResult {
  ok,
  http408,
  http504,
  localTimeout,
  transportTimeout,
  rejected,
  failed,
  cancelled,
  ambiguous,
}

void draftTiming(DraftStage stage, Stopwatch timer, DraftResult result) {
  if (const bool.fromEnvironment('NOURA_M6_PROFILE_DEV')) {
    debugPrintSynchronously(
      'NOURA86 stage=${stage.name} us=${timer.elapsedMicroseconds} result=${result.name}',
    );
  }
}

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

/// Keep every interior sample, including pauses. Discard only near-zero
/// edges with a 300 ms safety margin at each end. The result is owned by
/// the caller and can be cleared even if Android supplied a read-only view.
Uint8List prepareDraftWave(Uint8List source) {
  validateDraftWave(source);
  const header = 44, guard = 9600, minSaving = 6400;
  final pcm = ByteData.sublistView(source);
  bool quiet(int index) => pcm.getInt16(index, Endian.little).abs() <= 8;
  int start = header, end = source.length;
  while (start < end && quiet(start)) {
    start += 2;
  }
  while (end > start && quiet(end - 2)) {
    end -= 2;
  }
  start = (start - guard).clamp(header, source.length);
  end = (end + guard).clamp(header, source.length);
  final length = header + end - start;
  if (length < 8044 || source.length - length < minSaving) {
    return Uint8List.fromList(source);
  }
  final owned = Uint8List(length)
    ..setRange(0, header, source)
    ..setRange(header, length, source, start);
  ByteData.sublistView(owned)
    ..setUint32(4, length - 8, Endian.little)
    ..setUint32(40, length - header, Endian.little);
  return owned;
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
    final clock = Stopwatch()..start();
    var outcome = DraftResult.failed;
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
      final decoded = readVoiceTranscript(response.data);
      outcome = DraftResult.ok;
      return decoded;
    } on FunctionException catch (e) {
      outcome = switch (e.status) {
        408 => DraftResult.http408,
        504 => DraftResult.http504,
        _ => DraftResult.rejected,
      };
      throw switch (e.status) {
        0 => VoiceIssue.offline,
        401 => VoiceIssue.session,
        403 => VoiceIssue.denied,
        422 => VoiceIssue.unclear,
        429 => VoiceIssue.quota,
        408 || 504 => VoiceIssue.timeout,
        _ => VoiceIssue.unavailable,
      };
    } on TimeoutException {
      outcome = DraftResult.transportTimeout;
      throw VoiceIssue.timeout;
    } on VoiceIssue {
      rethrow;
    } catch (_) {
      throw VoiceIssue.unavailable;
    } finally {
      draftTiming(DraftStage.http, clock, outcome);
    }
  };
}
