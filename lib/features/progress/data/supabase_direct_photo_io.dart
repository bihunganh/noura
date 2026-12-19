import 'progress_candidate_http.dart' show progressCandidatePostgrestOptions;
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/supabase_config.dart';
import '../application/progress_controller.dart';
import '../application/progress_runtime_policy.dart';
import '../application/progress_photo_submission.dart';
import 'progress_direct_photo_gateway.dart';
import 'supabase_progress_gateway.dart';
import 'supabase_progress_media_credentials.dart';

/// Borrows existing user session, never Auth login/refresh/Storage admin keys.
/// Each operation freezes its bearer into a short-lived SDK transport. A shared
/// client's later account switch cannot relabel the original photo command.
final class SupabaseDirectPhotoIo implements ProgressDirectPhotoIo {
  SupabaseDirectPhotoIo({
    this.policy = const ProgressRuntimePolicy.closed(),
    required this.config,
    required this.client,
    required this.source,
  }) {
    if (!config.isValid ||
        config.normalizedUrl != progressMediaOrigin ||
        client.rest.url != '$progressMediaOrigin/rest/v1') {
      throw const ProgressPhotoSubmissionFailure();
    }
    source.addListener(_cancel);
  }
  final ProgressRuntimePolicy policy;
  final SupabaseConfig config;
  final SupabaseClient client;
  final SupabaseProgressSessionSource source;
  final _active = <http.Client>{};
  bool _disposed = false;
  void _cancel() {
    for (final c in [..._active]) {
      c.close();
    }
  }

  Future<T> _withSdk<T>(
    ProgressSessionScope scope,
    Future<T> Function(SupabaseClient) work,
  ) async {
    if (_disposed ||
        !policy.allowsWritesTo(config.normalizedUrl) ||
        !policy.allowsMutationOwner(scope.ownerId)) {
      throw const ProgressPhotoSubmissionFailure();
    }
    final lease = SupabaseProgressMediaCredentials(
      client: client,
      source: source,
    ).capture(scope);
    final token = client.auth.currentSession?.accessToken;
    void check() {
      if (_disposed ||
          token == null ||
          !lease.isCurrent() ||
          !identical(source.scope, scope)) {
        throw const ProgressPhotoSubmissionFailure();
      }
    }

    check();
    final transport = _PrivateSdkHttp(
      inner: policy.newHttpClient(),
      token: token!,
      key: config.normalizedPublishableKey,
      check: check,
    );
    _active.add(transport);
    final sdk = SupabaseClient(
      config.normalizedUrl,
      config.normalizedPublishableKey,
      httpClient: transport,
      postgrestOptions: progressCandidatePostgrestOptions,
      accessToken: () async {
        check();
        return token;
      },
    );
    var abandoned = false;
    try {
      final result = await work(sdk)
          .then((value) {
            if (abandoned) {
              if (value is Uint8List) value.fillRange(0, value.length, 0);
              throw const ProgressPhotoSubmissionFailure();
            }
            return value;
          })
          .timeout(
            const Duration(seconds: 15),
            onTimeout: () {
              abandoned = true;
              transport.close();
              throw const ProgressPhotoSubmissionFailure();
            },
          );
      try {
        check();
      } catch (_) {
        if (result is Uint8List) result.fillRange(0, result.length, 0);
        rethrow;
      }
      return result;
    } catch (_) {
      throw const ProgressPhotoSubmissionFailure();
    } finally {
      _active.remove(transport);
      transport.close();
      await sdk.dispose();
    }
  }

  @override
  Future<Map<String, dynamic>?> rpc(
    ProgressSessionScope scope,
    String name,
    Map<String, dynamic> fields,
  ) => _withSdk(scope, (sdk) async {
    if (!{
      'sdk_photo_reserve',
      'sdk_photo_begin',
      'sdk_photo_inspect',
      'sdk_photo_delete',
    }.contains(name)) {
      throw const ProgressPhotoSubmissionFailure();
    }
    final value = await sdk
        .schema('noura_progress_api')
        .rpc(name, params: fields);
    if (value == null) return null;
    if (value is! Map<String, dynamic>) {
      throw const ProgressPhotoSubmissionFailure();
    }
    return value;
  });
  @override
  Future<void> upload(
    ProgressSessionScope scope,
    String path,
    Uint8List jpeg,
  ) => _withSdk(scope, (sdk) async {
    await sdk.storage
        .from('progress-private')
        .uploadBinary(
          path,
          jpeg,
          fileOptions: const FileOptions(
            contentType: 'image/jpeg',
            cacheControl: '0',
            upsert: false,
          ),
          retryAttempts: 0,
        );
  });
  @override
  Future<void> remove(ProgressSessionScope scope, String path) =>
      _withSdk(scope, (sdk) async {
        await sdk.storage.from('progress-private').remove([path]);
      });
  @override
  Future<Uint8List> download(ProgressSessionScope scope, String path) =>
      _withSdk(
        scope,
        (sdk) => sdk.storage.from('progress-private').download(path),
      );
  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    source.removeListener(_cancel);
    _cancel();
  }
}

/// Guards the SDK's actual HTTP boundary, not just its declared destination.
/// Closed redirect/cookie/cache/retry path, bounded streamed response and close
/// on session change. No custom credentials or alternate Storage hostname.
final class _PrivateSdkHttp extends http.BaseClient {
  _PrivateSdkHttp({
    required this.token,
    required this.key,
    required this.check,
    http.Client? inner,
  }) : _inner = inner ?? http.Client();
  final String token, key;
  final void Function() check;
  final http.Client _inner;
  bool _closed = false;
  static final _uploadPath = RegExp(
    r'^/storage/v1/object/progress-private/[0-9a-f-]{36}/[0-9a-f-]{36}\.jpg$',
  );
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    check();
    final u = request.url;
    final rpc =
        request.method == 'POST' &&
        {
          '/rest/v1/rpc/sdk_photo_reserve',
          '/rest/v1/rpc/sdk_photo_begin',
          '/rest/v1/rpc/sdk_photo_inspect',
          '/rest/v1/rpc/sdk_photo_delete',
        }.contains(u.path);
    final storage =
        (request.method == 'POST' &&
            _uploadPath.hasMatch(u.path) &&
            request.headers['x-upsert'] == 'false') ||
        // Accept the locked SDK's download route, then use the session-checked
        // Edge POST. Direct authenticated Storage byte GET remains denied.
        (request.method == 'GET' && _uploadPath.hasMatch(u.path)) ||
        (request.method == 'DELETE' &&
            u.path == '/storage/v1/object/progress-private');
    if (_closed ||
        u.origin != progressMediaOrigin ||
        // storage_client.download appends an empty query map (trailing '?').
        // No actual query option, transform, cache nonce or signed token.
        u.query.isNotEmpty ||
        u.hasFragment ||
        u.userInfo.isNotEmpty ||
        !(rpc || storage) ||
        request.headers['Authorization'] != 'Bearer $token' ||
        request.headers['apikey'] != key) {
      throw const ProgressPhotoSubmissionFailure();
    }
    var outbound = request;
    if (request.method == 'GET') {
      final tail = u.pathSegments;
      outbound =
          http.Request(
              'POST',
              Uri.parse(
                '$progressMediaOrigin/functions/v1/noura-progress-photo-read',
              ),
            )
            ..headers.addAll(request.headers)
            ..headers['Content-Type'] = 'application/json'
            ..body = jsonEncode({
              'owner_id': tail[tail.length - 2],
              'photo_id': tail.last.substring(0, tail.last.length - 4),
            })
            ..persistentConnection = request.persistentConnection;
    }
    outbound.followRedirects = false;
    outbound.maxRedirects = 0;
    outbound.headers.remove('cookie');
    outbound.headers['Cache-Control'] = 'no-store';
    outbound.headers['Accept-Encoding'] = 'identity';
    final response = await _inner.send(outbound);
    check();
    if (request.method == 'GET' &&
        response.statusCode == 200 &&
        (response.headers['content-type']?.split(';').first != 'image/jpeg' ||
            response.headers['cache-control']?.contains('no-store') != true ||
            response.headers['x-noura-photo-version'] != '3')) {
      await response.stream.listen((_) {}).cancel();
      throw const ProgressPhotoSubmissionFailure();
    }
    if (response.isRedirect ||
        response.headers.containsKey('location') ||
        response.headers.containsKey('content-encoding') &&
            response.headers['content-encoding'] != 'identity') {
      await response.stream.listen((_) {}).cancel();
      throw const ProgressPhotoSubmissionFailure();
    }
    final limit = request.method == 'GET' ? 5242880 : 65536;
    var count = 0;
    final stream = response.stream.map((part) {
      check();
      count += part.length;
      if (count > limit) {
        close();
        throw const ProgressPhotoSubmissionFailure();
      }
      return part;
    });
    return http.StreamedResponse(
      stream,
      response.statusCode,
      // Like the C11 transport, discard server cookies at the HTTP boundary.
      // A successful reservation must not be mistaken for a lost response.
      headers: Map<String, String>.of(response.headers)
        ..removeWhere((name, _) => name.toLowerCase() == 'set-cookie'),
      reasonPhrase: response.reasonPhrase,
      request: outbound,
      contentLength: response.contentLength,
    );
  }

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    _inner.close();
  }
}

/// Exercises the same request guard with an in-memory HTTP client. Does not
/// bypass the production runtime gate, credential lease, or change the origin.
@visibleForTesting
http.Client createProgressPhotoSdkTransportForTesting({
  required http.Client inner,
  required String token,
  required String key,
  required void Function() check,
}) => _PrivateSdkHttp(inner: inner, token: token, key: key, check: check);
