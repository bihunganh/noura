import 'progress_media_transport.dart';
import 'progress_media_http_unsupported.dart'
    if (dart.library.io) 'progress_media_http_io.dart'
    as platform;

/// Native-only composition, never called by the default app providers.
ProgressMediaHttp createProgressMediaHttp() =>
    platform.createProgressMediaHttp();
