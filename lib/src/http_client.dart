import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'activity_log.dart';

/// An `http` client that records every call in the activity log.
///
/// Use it wherever an [http.Client] is accepted, including packages that take
/// one, such as Chopper or GraphQL clients:
///
/// ```dart
/// final client = ActivityLogClient();
/// await client.get(Uri.parse('https://example.com/items'));
/// ```
///
/// Top-level `http.get` calls have no client. For those, run everything in
/// `main` inside `http.runWithClient(() { ... }, ActivityLogClient.new)`.
class ActivityLogClient extends http.BaseClient {
  /// Sends through [inner], or a new default client when it is omitted.
  /// [isFailure] and [messageOf] override the rules from [ActivityLog.start].
  ActivityLogClient({http.Client? inner, this.isFailure, this.messageOf})
    : _inner = inner ?? Zone.root.run(http.Client.new);

  final http.Client _inner;
  final bool Function(Object? data)? isFailure;
  final String? Function(Object? data)? messageOf;

  /// Larger bodies are noted by size only. Cutting JSON would stop its
  /// secrets from being recognised.
  static const _maxBody = 2 * 1024 * 1024;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (!ActivityLog.isEnabled) return _inner.send(request);
    final clock = Stopwatch()..start();
    final sent = _requestBody(request);
    final http.StreamedResponse response;
    try {
      response = await _inner.send(request);
    } catch (error) {
      _record(request, sent, clock, error: error);
      rethrow;
    }

    final bytes = BytesBuilder(copy: false);
    var length = 0;
    var recorded = false;
    void finish({Object? error, bool cancelled = false}) {
      if (recorded) return;
      recorded = true;
      _record(
        request,
        sent,
        clock,
        status: response.statusCode,
        received: _text(
          bytes.takeBytes(),
          length,
          response.headers['content-type'],
        ),
        error: error,
        cancelled: cancelled,
      );
    }

    // Passes the body through as it arrives, so streaming still streams.
    late final StreamSubscription<List<int>> source;
    late final StreamController<List<int>> body;
    body = StreamController<List<int>>(
      sync: true,
      onListen: () => source = response.stream.listen(
        (chunk) {
          length += chunk.length;
          if (length <= _maxBody) bytes.add(chunk);
          body.add(chunk);
        },
        onError: (Object error, StackTrace stack) {
          finish(error: error);
          body.addError(error, stack);
        },
        onDone: () {
          finish();
          body.close();
        },
      ),
      onPause: () => source.pause(),
      onResume: () => source.resume(),
      onCancel: () {
        finish(cancelled: true);
        return source.cancel();
      },
    );
    return _copy(response, body.stream);
  }

  @override
  void close() => _inner.close();

  void _record(
    http.BaseRequest request,
    Object? sent,
    Stopwatch clock, {
    int? status,
    Object? received,
    Object? error,
    bool cancelled = false,
  }) {
    try {
      final data = _decoded(received);
      final path = request.url.path;
      final aborted = cancelled || error is http.RequestAbortedException;
      final rejected =
          (isFailure ?? ActivityLog.failureOf)?.call(data) ?? false;
      ActivityLog.recordExchange(
        method: request.method,
        path: path.startsWith('/') ? path.substring(1) : path,
        url: request.url.toString(),
        headers: request.headers,
        requestBody: sent,
        responseBody: data,
        statusCode: status,
        elapsedMs: clock.elapsedMilliseconds,
        cancelled: aborted,
        failed:
            !aborted &&
            (error != null || (status != null && status >= 400) || rejected),
        message:
            shortMessage((messageOf ?? ActivityLog.messageOf)?.call(data)) ??
            switch (error) {
              null => null,
              TimeoutException() => 'Timed out',
              _ => 'Could not connect',
            },
      );
    } catch (failure) {
      debugPrint('ActivityLogClient._record failed: $failure');
    }
  }

  Object? _requestBody(http.BaseRequest request) {
    if (request is http.MultipartRequest) {
      return {
        'fields': request.fields,
        'files': [for (final file in request.files) file.field],
      };
    }
    if (request is! http.Request) return '<streamed body>';
    final bytes = request.bodyBytes;
    if (bytes.isEmpty) return null;
    final type = request.headers['content-type'];
    // As a map, so that a password field is recognised.
    if (type != null && type.contains('x-www-form-urlencoded')) {
      try {
        return request.bodyFields;
      } catch (_) {
        return '<${bytes.length} bytes>';
      }
    }
    return _decoded(_text(bytes, bytes.length, type));
  }

  Object? _text(List<int> bytes, int length, String? type) {
    if (length == 0) return null;
    final kind = type?.toLowerCase() ?? '';
    final readable =
        kind.isEmpty ||
        kind.startsWith('text/') ||
        ['json', 'xml', 'javascript', 'urlencoded'].any(kind.contains);
    if (!readable || length > _maxBody) return '<$length bytes>';
    try {
      return utf8.decode(bytes);
    } on FormatException {
      return kind.isEmpty ? '<$length bytes>' : latin1.decode(bytes);
    }
  }

  Object? _decoded(Object? data) {
    if (data is! String) return data;
    try {
      return jsonDecode(data);
    } on FormatException {
      return data;
    }
  }

  http.StreamedResponse _copy(
    http.StreamedResponse from,
    Stream<List<int>> stream,
  ) {
    if (from case http.BaseResponseWithUrl(:final url)) {
      return _ResponseWithUrl(from, stream, url);
    }
    return http.StreamedResponse(
      stream,
      from.statusCode,
      contentLength: from.contentLength,
      request: from.request,
      headers: from.headers,
      isRedirect: from.isRedirect,
      persistentConnection: from.persistentConnection,
      reasonPhrase: from.reasonPhrase,
    );
  }
}

class _ResponseWithUrl extends http.StreamedResponse
    implements http.BaseResponseWithUrl {
  _ResponseWithUrl(
    http.StreamedResponse from,
    Stream<List<int>> stream,
    this.url,
  ) : super(
        stream,
        from.statusCode,
        contentLength: from.contentLength,
        request: from.request,
        headers: from.headers,
        isRedirect: from.isRedirect,
        persistentConnection: from.persistentConnection,
        reasonPhrase: from.reasonPhrase,
      );

  @override
  final Uri url;
}
