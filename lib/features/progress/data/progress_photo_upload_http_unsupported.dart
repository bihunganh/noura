import '../application/progress_photo_submission.dart';
import 'progress_photo_upload_gateway.dart';

ProgressPhotoUploadHttp createProgressPhotoUploadHttp() =>
    throw const ProgressPhotoSubmissionFailure();
ProgressPhotoUploadHttp createProgressPhotoUploadHttpForLoopback(Uri origin) =>
    throw const ProgressPhotoSubmissionFailure();
