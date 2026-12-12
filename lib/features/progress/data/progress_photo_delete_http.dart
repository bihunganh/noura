import '../application/progress_photo_deletion.dart';
import 'progress_photo_upload_gateway.dart';
import 'progress_photo_delete_http_unsupported.dart'
    if (dart.library.io) 'progress_photo_delete_http_io.dart'
    as platform;

/// Uncomposed native-only port. Defaults remain disabled by the write gate.
ProgressPhotoUploadHttp createProgressPhotoDeleteHttp() =>
    platform.createProgressPhotoDeleteHttp();

ProgressPhotoUploadHttp createProgressPhotoDeleteHttpForLoopback(Uri origin) {
  if (origin.scheme != 'http' ||
      !{'127.0.0.1', '::1'}.contains(origin.host) ||
      origin.userInfo.isNotEmpty ||
      origin.path.isNotEmpty ||
      origin.hasQuery ||
      origin.hasFragment) {
    throw const ProgressPhotoDeleteFailure();
  }
  return platform.createProgressPhotoDeleteHttpForLoopback(origin);
}
