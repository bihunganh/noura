import '../application/progress_photo_submission.dart';
import 'progress_photo_upload_gateway.dart';
import 'progress_photo_upload_http_unsupported.dart'
    if (dart.library.io) 'progress_photo_upload_http_io.dart'
    as platform;

/// Uncomposed native-only port. Defaults remain disabled by the write gate.
ProgressPhotoUploadHttp createProgressPhotoUploadHttp() =>
    platform.createProgressPhotoUploadHttp();

ProgressPhotoUploadHttp createProgressPhotoUploadHttpForLoopback(Uri origin) {
  if (origin.scheme != 'http' ||
      !{'127.0.0.1', '::1'}.contains(origin.host) ||
      origin.userInfo.isNotEmpty ||
      origin.path.isNotEmpty ||
      origin.hasQuery ||
      origin.hasFragment) {
    throw const ProgressPhotoSubmissionFailure();
  }
  return platform.createProgressPhotoUploadHttpForLoopback(origin);
}
