import 'dart:io';
import 'dart:typed_data';

import '../application/progress_photo_submission.dart';
import '../application/progress_controller.dart';
import 'progress_media_transport.dart';
import 'progress_photo_upload_gateway.dart';

ProgressPhotoUploadHttp createProgressPhotoUploadHttp() =>
    _NativePhotoHttp(progressMediaOrigin, false);
ProgressPhotoUploadHttp createProgressPhotoUploadHttpForLoopback(Uri origin) =>
    _loopback(origin);

ProgressPhotoUploadHttp _loopback(Uri origin) {
  if (origin.scheme != 'http' ||
      !{'127.0.0.1', '::1'}.contains(origin.host) ||
      origin.userInfo.isNotEmpty ||
      origin.path.isNotEmpty ||
      origin.hasQuery ||
      origin.hasFragment) {
    throw const ProgressPhotoSubmissionFailure();
  }
  return _NativePhotoHttp(origin.toString(), true);
}

final class _NativePhotoHttp implements ProgressPhotoUploadHttp {
  _NativePhotoHttp(this.origin, this.testOnly);
  final String origin;
  final bool testOnly;
  @override
  Future<ProgressMediaHttpResponse> post({
    required Uri uri,
    required Map<String, String> headers,
    required Uint8List body,
    required ProgressMediaCancellation cancellation,
  }) async {
    if ((!testOnly && !progressWritesEnabled) ||
        cancellation.cancelled ||
        !{
          '$origin/functions/v1/progress-media/upload',
          '$origin/functions/v1/progress-media/reconcile',
        }.contains(uri.toString())) {
      throw const ProgressPhotoSubmissionFailure();
    }
    final client = HttpClient()..autoUncompress = false;
    cancellation.done.then((_) => client.close(force: true));
    try {
      final request = await client.postUrl(uri);
      if (cancellation.cancelled) throw const ProgressPhotoSubmissionFailure();
      request.followRedirects = false;
      request.maxRedirects = 0;
      headers.forEach(request.headers.set);
      request.contentLength = body.length;
      request.add(body);
      final response = await request.close();
      final safe = <String, String>{};
      response.headers.forEach((key, values) {
        if (values.length != 1) throw const ProgressPhotoSubmissionFailure();
        safe[key.toLowerCase()] = values.single;
      });
      return ProgressMediaHttpResponse(
        status: response.statusCode,
        headers: safe,
        body: response,
      );
    } catch (_) {
      client.close(force: true);
      throw const ProgressPhotoSubmissionFailure();
    }
  }
}
