import '../application/progress_photo_deletion.dart';
import 'progress_photo_upload_gateway.dart';

ProgressPhotoUploadHttp createProgressPhotoDeleteHttp() =>
    throw const ProgressPhotoDeleteFailure();
ProgressPhotoUploadHttp createProgressPhotoDeleteHttpForLoopback(Uri origin) =>
    throw const ProgressPhotoDeleteFailure();
