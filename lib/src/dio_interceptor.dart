import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'activity_log.dart';

const _startKey = 'activityLogStartMs';

/// Copies each API call into the daily activity log.
///
/// Prefer configuring [isFailure] / [messageOf] once in [ActivityLog.start],
/// then add `ActivityLogInterceptor()` with no arguments. Constructor
/// arguments still override those defaults for a single Dio client.
class ActivityLogInterceptor extends Interceptor {
  ActivityLogInterceptor({this.isFailure, this.messageOf});

  final bool Function(Object? data)? isFailure;
  final String? Function(Object? data)? messageOf;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    options.extra[_startKey] = DateTime.now().millisecondsSinceEpoch;
    handler.next(options);
  }

  @override
  void onResponse(
    Response<dynamic> response,
    ResponseInterceptorHandler handler,
  ) {
    _record(response.requestOptions, response: response);
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    _record(err.requestOptions, error: err);
    handler.next(err);
  }

  void _record(
    RequestOptions options, {
    Response<dynamic>? response,
    DioException? error,
  }) {
    try {
      final start = options.extra[_startKey];
      final elapsed = start is int
          ? DateTime.now().millisecondsSinceEpoch - start
          : 0;
      final body = response?.data ?? error?.response?.data;
      final status = response?.statusCode ?? error?.response?.statusCode;
      final cancelled = error?.type == DioExceptionType.cancel;
      final reject = isFailure ?? ActivityLog.failureOf;
      final noteOf = messageOf ?? ActivityLog.messageOf;
      final rejected = reject?.call(body) ?? false;
      final failed =
          !cancelled &&
          (error != null || (status != null && status >= 400) || rejected);
      ActivityLog.recordExchange(
        method: options.method,
        path: _path(options),
        url: options.uri.toString(),
        headers: {
          for (final entry in options.headers.entries)
            entry.key: entry.value as Object?,
        },
        requestBody: _plain(options.data),
        responseBody: _plain(body),
        statusCode: status,
        elapsedMs: elapsed,
        cancelled: cancelled,
        failed: failed,
        message:
            shortMessage(noteOf?.call(body)) ??
            (error == null ? null : _failure(error)),
      );
    } catch (failure) {
      debugPrint('ActivityLogInterceptor._record failed: $failure');
    }
  }

  String _path(RequestOptions options) {
    final path = options.path.split('?').first;
    if (path.isNotEmpty && !path.startsWith('http')) return path;
    final uriPath = options.uri.path;
    return uriPath.startsWith('/') ? uriPath.substring(1) : uriPath;
  }

  String? _failure(DioException error) {
    // By name, because newer Dio versions add kinds of timeout.
    if (error.type.name.endsWith('Timeout')) return 'Timed out';
    if (error.type == DioExceptionType.connectionError) {
      return 'Could not connect';
    }
    if (error.type == DioExceptionType.badCertificate) {
      return 'Connection was blocked';
    }
    return null;
  }

  Object? _plain(Object? data) {
    if (data is Uint8List) return '<${data.length} bytes>';
    if (data is FormData) {
      return {
        'fields': {for (final field in data.fields) field.key: field.value},
        'files': [for (final file in data.files) file.key],
      };
    }
    return data;
  }
}
