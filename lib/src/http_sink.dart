import 'dart:io';

import 'package:flutter/foundation.dart';

/// Sends each activity line to the log server on the developer's computer.
/// That server writes `activity-logs/` in the project, which the app cannot
/// reach itself. Its address arrives as Dart defines when the app is built.
class ActivityLogSink {
  ActivityLogSink({
    this.port = const int.fromEnvironment('ACTIVITY_LOG_PORT'),
    this.token = const String.fromEnvironment('ACTIVITY_LOG_TOKEN'),
    this.lanHosts = const String.fromEnvironment('ACTIVITY_LOG_HOST'),
  }) {
    if (isConfigured) return;
    debugPrint(
      'Activity log is off for this run: the app was started without it. '
      'Use: dart run activity_log:run',
    );
  }

  final int port;
  final String token;

  /// Comma-separated addresses of the computer on the local network.
  final String lanHosts;

  /// Whether this build knows where the log server is.
  bool get isConfigured => !kIsWeb && port > 0 && token.isNotEmpty;

  late final _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 2);

  final _queue = <_Outgoing>[];
  Future<void> _pending = Future<void>.value();
  bool _pumping = false;
  bool _closed = false;
  bool _reportedOffline = false;
  String? _workingHost;

  /// Queues [line] for the dev log server and retries until it is accepted.
  /// A missed server is reported once so logging cannot break a screen.
  void appendLine(String line) {
    _enqueue(_Outgoing('/log', line), limit: 400);
  }

  /// Queues a full HTTP block. Newlines are kept; the server writes them to
  /// `http-logs/` because the phone cannot write that folder itself.
  void appendHttp(String body) {
    _enqueue(_Outgoing('/http', body), limit: 8);
  }

  void _enqueue(_Outgoing item, {required int limit}) {
    if (_closed || !isConfigured) return;
    _queue.add(item);
    final overflow = _queue.where((entry) => entry.path == item.path).length;
    if (overflow > limit) {
      final index = _queue.indexWhere((entry) => entry.path == item.path);
      if (index >= 0) _queue.removeAt(index);
    }
    _pump();
  }

  /// Closes the connection used to reach the dev log server.
  void close() {
    if (_closed) return;
    _closed = true;
    _queue.clear();
    if (isConfigured) _client.close(force: true);
  }

  void _pump() {
    if (_pumping || _closed) return;
    _pumping = true;
    _pending = _pending.then((_) async {
      while (_queue.isNotEmpty && !_closed) {
        final item = _queue.first;
        try {
          await _send(item.path, item.body);
          // The queue may have dropped its oldest line during the send.
          _queue.remove(item);
          _reportedOffline = false;
        } catch (error) {
          if (!_reportedOffline) {
            _reportedOffline = true;
            debugPrint(
              'ActivityLogSink.appendLine failed: $error. '
              'Start the log server with: dart run activity_log:serve',
            );
          }
          await Future<void>.delayed(const Duration(seconds: 2));
        }
      }
      _pumping = false;
    });
  }

  Future<void> _send(String path, String body) async {
    Object? lastError;
    for (final host in _hosts) {
      try {
        await _post(host, path, body);
        _workingHost = host;
        return;
      } catch (error) {
        lastError = error;
      }
    }
    _workingHost = null;
    throw lastError ?? const HttpException('Activity log server unreachable');
  }

  List<String> get _hosts {
    final working = _workingHost;
    if (working != null) return [working];
    return [
      // This computer for desktop apps, the iOS simulator and, through
      // `adb reverse`, Android devices.
      '127.0.0.1',
      // The Android emulator's name for the computer.
      if (Platform.isAndroid) '10.0.2.2',
      ...lanHosts.split(',').where((host) => host.isNotEmpty),
    ];
  }

  Future<void> _post(String host, String path, String body) async {
    final request = await _client.post(host, port, path);
    request.headers.set('x-activity-log-token', token);
    request.headers.contentType = ContentType(
      'text',
      'plain',
      charset: 'utf-8',
    );
    request.write(body);
    final response = await request.close().timeout(
      path == '/http'
          ? const Duration(seconds: 15)
          : const Duration(seconds: 2),
    );
    await response.drain<void>();
    if (response.statusCode != HttpStatus.noContent) {
      throw HttpException(
        'Activity log server returned ${response.statusCode}',
      );
    }
  }
}

class _Outgoing {
  const _Outgoing(this.path, this.body);

  final String path;
  final String body;
}
