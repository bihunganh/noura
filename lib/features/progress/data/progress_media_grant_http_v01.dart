import 'progress_media_transport.dart';
import 'progress_media_http_unsupported.dart'
    if (dart.library.io) 'progress_media_grant_http_io_v01.dart'
    as platform;

/// Explicit future native composition only. No construction/route auto-opt-in.
ProgressMediaHttp createProgressMediaGrantHttp() =>
    platform.createProgressMediaHttp();
