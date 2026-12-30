import 'dart:io';

import '../application/progress_private_media_controller.dart';
import 'progress_media_transport.dart';

ProgressMediaHttp createProgressMediaHttp() => _GrantHttp();

final class _GrantHttp implements ProgressMediaHttp {
  @override
  Future<ProgressMediaHttpResponse> post({
    required Uri uri,
    required Map<String, String> headers,
    required String body,
    required ProgressMediaCancellation cancellation,
  }) async {
    if (cancellation.cancelled ||
        uri.toString() !=
            '$progressMediaOrigin/functions/v1/progress-media/grant') {
      throw const ProgressMediaFailure();
    }
    final client = HttpClient()..autoUncompress = false;
    cancellation.done.then((_) => client.close(force: true));
    try {
      final request = await client.postUrl(uri);
      if (cancellation.cancelled) throw const ProgressMediaFailure();
      request.followRedirects = false;
      request.maxRedirects = 0;
      headers.forEach(request.headers.set);
      request.write(body);
      final response = await request.close();
      final result = <String, String>{};
      response.headers.forEach((key, values) {
        if (values.length != 1) throw const ProgressMediaFailure();
        result[key.toLowerCase()] = values.single;
      });
      return ProgressMediaHttpResponse(
        status: response.statusCode,
        headers: result,
        body: response,
      );
    } catch (_) {
      client.close(force: true);
      throw const ProgressMediaFailure();
    }
  }
}
