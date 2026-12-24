import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'ports.dart';

/// Sends each activity line to the log server on the developer's computer.
/// That server writes `activity-logs/` in the project, which the app cannot
/// reach itself.
///
/// The server is found by the project's name. When the app was launched with
/// `activity_log:run`, its exact address arrives as Dart defines instead,
/// which a phone on Wi-Fi needs.
class ActivityLogSink {
  ActivityLogSink({
    this.port = const int.fromEnvironment('ACTIVITY_LOG_PORT'),
    this.token = const String.fromEnvironment('ACTIVITY_LOG_TOKEN'),
    this.lanHosts = const String.fromEnvironment('ACTIVITY_LOG_HOST'),
    this.projects = const [],
    this.enableUI = true,
  });

  final int port;
  final String token;

  /// Comma-separated addresses of the computer on the local network.
  final String lanHosts;

  /// Names the app's project may have, used when there is no [token]. A server
  /// accepts only its own.
  final List<String> projects;

  /// Whether the server should build the web page, or only a text file.
  final bool enableUI;

  bool get _hasAddress => port > 0 && token.isNotEmpty;

  /// Whether this build knows where the log server is.
  bool get isConfigured => !kIsWeb && (_hasAddress || projects.isNotEmpty);

  final _session = Random().nextInt(1 << 30).toRadixString(36);
  int _count = 0;

  late final _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 2);

  final _queue = <_Outgoing>[];
  Future<void> _pending = Future<void>.value();
  bool _pumping = false;
  bool _closed = false;
  bool _reportedOffline = false;
  _Address? _working;

  /// Queues [line] for the dev log server and retries until it is accepted.
  /// A missed server is reported once so logging cannot break a screen.
  void appendLine(String line) {
    _enqueue(_Outgoing('/log', line, _nextId()), limit: 400);
  }

  /// Queues a full HTTP block. Newlines are kept; the server writes them to
  /// `http-logs/` because the phone cannot write that folder itself.
  void appendHttp(String body) {
    _enqueue(_Outgoing('/http', body, _nextId()), limit: 8);
  }

  String _nextId() => '$_session-${_count++}';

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
          await _send(item);
          // The queue may have dropped its oldest line during the send.
          _queue.remove(item);
          _reportedOffline = false;
        } catch (error) {
          if (!_reportedOffline) {
            _reportedOffline = true;
            debugPrint(
              'Activity log is not connected yet. The app is not affected, and '
              'it keeps trying. On a real iPhone, launch with: '
              'dart run activity_log:run ($error)',
            );
          }
          await Future<void>.delayed(const Duration(seconds: 2));
        }
      }
      _pumping = false;
    });
  }

  Future<void> _send(_Outgoing item) async {
    final address = _working ??= await _find();
    try {
      await _post(address, item);
    } catch (_) {
      _working = null;
      rethrow;
    }
  }

  /// The first address that answers. All are asked at once, because Windows
  /// needs two seconds to report that nothing listens on a port.
  Future<_Address> _find() async {
    final addresses = _addresses;
    if (addresses.length == 1) return addresses.single;
    final found = Completer<_Address>();
    var waiting = addresses.length;
    for (final address in addresses) {
      unawaited(
        _answers(address).then((answers) {
          if (found.isCompleted) return;
          if (answers) return found.complete(address);
          if (--waiting == 0) {
            found.completeError(const HttpException('No log server found'));
          }
        }),
      );
    }
    return found.future;
  }

  Future<bool> _answers(_Address address) async {
    try {
      final request = await _client.get(address.host, address.port, '/health');
      _identify(request, address);
      final response = await request.close().timeout(
        const Duration(seconds: 3),
      );
      await response.drain<void>();
      return response.statusCode == HttpStatus.noContent;
    } catch (_) {
      return false;
    }
  }

  void _identify(HttpClientRequest request, _Address address) {
    if (address.project case final project?) {
      request.headers.set('x-activity-log-project', project);
    } else {
      request.headers.set('x-activity-log-token', token);
    }
  }

  List<_Address> get _addresses {
    final hosts = [
      // This computer for desktop apps, the iOS simulator and, through
      // `adb reverse`, Android devices.
      '127.0.0.1',
      // The Android emulator's name for the computer.
      if (Platform.isAndroid) '10.0.2.2',
      ...lanHosts.split(',').where((host) => host.isNotEmpty),
    ];
    return [
      for (final host in hosts)
        if (_hasAddress)
          (host: host, port: port, project: null)
        else
          for (final project in projects)
            for (final port in projectPorts(project))
              (host: host, port: port, project: project),
    ];
  }

  Future<void> _post(_Address address, _Outgoing item) async {
    final request = await _client.post(address.host, address.port, item.path);
    _identify(request, address);
    // Lets the server ignore a line it already has.
    request.headers.set('x-activity-log-id', item.id);
    if (!enableUI) request.headers.set('x-activity-log-ui', 'off');
    request.headers.contentType = ContentType(
      'text',
      'plain',
      charset: 'utf-8',
    );
    request.write(item.body);
    final response = await request.close().timeout(const Duration(seconds: 15));
    await response.drain<void>();
    if (response.statusCode != HttpStatus.noContent) {
      throw HttpException(
        'Activity log server returned ${response.statusCode}',
      );
    }
  }
}

typedef _Address = ({String host, int port, String? project});

class _Outgoing {
  const _Outgoing(this.path, this.body, this.id);

  final String path;
  final String body;
  final String id;
}
