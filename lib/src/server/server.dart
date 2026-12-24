import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../ports.dart';
import 'adb.dart';
import 'config.dart';
import 'log_writer.dart';
import 'project.dart';

const _tokenHeader = 'x-activity-log-token';
const _projectHeader = 'x-activity-log-project';
const _idHeader = 'x-activity-log-id';
const _uiHeader = 'x-activity-log-ui';

/// Receives lines from one project's app and writes them to its folder.
class LogServer {
  LogServer._(
    this.config,
    this._http,
    this._writer,
    this._root,
    this._log, {
    required bool automatic,
  }) : _saved = !automatic;

  final ServerConfig config;
  final HttpServer _http;
  final LogWriter _writer;
  final Directory _root;
  final void Function(String line) _log;
  late final _project = packageName(_root) ?? '';
  Timer? _adbTimer;
  Timer? _idleTimer;
  final _idle = Stopwatch()..start();

  /// Whether the project's folder has been created. An automatic server waits
  /// for the first line, so builds and tests leave nothing behind.
  bool _saved;

  /// Recently received lines. An app that got no answer sends a line again.
  final _received = <String>{};
  final _done = Completer<void>();

  /// Completes after [close], including a stop request from another process.
  Future<void> get done => _done.future;

  /// Today's page, which exists once the app has sent something.
  String get reportPath => _writer.reportFile(dayName(DateTime.now()));

  /// Starts a server for [root], or returns null when this project already
  /// has one. A port held by anything else is replaced with a free one.
  static Future<LogServer?> start(
    Directory root, {
    required String title,
    required void Function(String line) log,
    bool forwardAndroid = true,
    bool automatic = false,
  }) async {
    var config = ServerConfig.load(root).copyWith(hosts: await lanAddresses());
    final ports = projectPorts(packageName(root) ?? '');
    if (automatic && !await isRunning(config)) {
      // Another copy of this project, such as a second clone. The one that was
      // launched last gets the log.
      for (final port in ports) {
        await _ask(port, 'POST', '/stop', project: packageName(root));
      }
    }
    HttpServer? http;
    for (var attempt = 0; http == null; attempt++) {
      if (await isRunning(config)) {
        if (!automatic) config.save(root);
        return null;
      }
      try {
        // Every interface, so a phone on the same Wi-Fi can connect. Lines
        // without this project's token are refused.
        http = await HttpServer.bind(InternetAddress.anyIPv4, config.port);
      } on SocketException {
        if (attempt >= 20) rethrow;
        // Another start of this same project may be a moment ahead.
        await Future<void>.delayed(const Duration(milliseconds: 300));
        if (await isRunning(config)) continue;
        config = config.copyWith(
          port: ports[(ports.indexOf(config.port) + 1) % ports.length],
        );
      }
    }
    try {
      if (!automatic) config.save(root);
      final writer = LogWriter(
        Directory('${root.path}/activity-logs'),
        title,
        log,
      );
      if (!automatic) {
        writer.watchDay();
      }
      final server = LogServer._(
        config,
        http,
        writer,
        root,
        log,
        automatic: automatic,
      );
      if (automatic) server._closeWhenIdle();
      http.listen(server._handle);
      if (forwardAndroid) {
        final adb = AdbForwarder(root, config.port, log);
        server._adbTimer = Timer.periodic(const Duration(seconds: 2), (timer) {
          // Nothing is being recorded, so look for phones less often.
          final resting = server._idle.elapsed > const Duration(minutes: 10);
          if (!resting || timer.tick % 15 == 0) adb.forward();
        });
        unawaited(adb.forward());
      }
      return server;
    } catch (_) {
      await http.close(force: true);
      rethrow;
    }
  }

  /// Whether [config]'s port is answered by this project's own server.
  static Future<bool> isRunning(ServerConfig config) =>
      _ask(config.port, 'GET', '/health', token: config.token);

  /// Asks this project's running server to stop.
  static Future<bool> stop(ServerConfig config) =>
      _ask(config.port, 'POST', '/stop', token: config.token);

  static Future<bool> _ask(
    int port,
    String method,
    String path, {
    String? token,
    String? project,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 1);
    try {
      final request = await client.open(method, '127.0.0.1', port, path);
      if (token != null) request.headers.set(_tokenHeader, token);
      if (project != null) request.headers.set(_projectHeader, project);
      final response = await request.close().timeout(
        const Duration(seconds: 2),
      );
      return response.statusCode == HttpStatus.noContent;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  /// Stops a server nobody has used for a while: soon when the build was not
  /// followed by a run, later when an app may only be resting.
  void _closeWhenIdle() {
    _idleTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      final limit = Duration(minutes: _saved ? 12 * 60 : 15);
      if (_idle.elapsed > limit) close();
    });
  }

  /// This project's token, or its name when sent from this computer. A web
  /// page cannot add the name: browsers ask first, and are refused.
  bool _isAllowed(HttpRequest request) {
    if (request.headers.value(_tokenHeader) == config.token) return true;
    return _project.isNotEmpty &&
        request.headers.value(_projectHeader) == _project &&
        (request.connectionInfo?.remoteAddress.isLoopback ?? false);
  }

  /// Runs [write] unless this line was already received.
  Future<void> _once(HttpRequest request, Future<void> Function() write) async {
    _idle.reset();
    if (!_saved) {
      _saved = true;
      config.save(_root);
      _writer.watchDay();
    }
    final id = request.headers.value(_idHeader);
    if (id != null && !_received.add(id)) return;
    if (_received.length > 2000) _received.remove(_received.first);
    try {
      await write();
    } catch (_) {
      _received.remove(id);
      rethrow;
    }
  }

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    var stopping = false;
    try {
      if (!_isAllowed(request)) {
        response.statusCode = HttpStatus.forbidden;
      } else {
        response.statusCode = HttpStatus.noContent;
        switch ((request.method, request.uri.path)) {
          case ('GET', '/health'):
            break;
          case ('POST', '/log'):
            final body = await utf8.decoder.bind(request).join();
            final line = body.replaceAll(RegExp(r'[\r\n]+'), ' ').trim();
            if (line.isNotEmpty) {
              final page = request.headers.value(_uiHeader) != 'off';
              await _once(
                request,
                () => page ? _writer.append(line) : _writer.appendText(line),
              );
            }
          case ('POST', '/http'):
            final body = await utf8.decoder.bind(request).join();
            await _once(request, () => appendHttpLog(_root, body));
          case ('POST', '/stop'):
            stopping = true;
          default:
            response.statusCode = HttpStatus.notFound;
        }
      }
    } catch (error) {
      _log('activity log write failed: $error');
      response.statusCode = HttpStatus.internalServerError;
    }
    try {
      await response.close();
    } catch (_) {
      // The app closed first. The line is already written.
    }
    if (stopping) await close();
  }

  /// Finishes queued writes, updates the page and frees the port.
  Future<void> close() async {
    if (_done.isCompleted) return;
    _adbTimer?.cancel();
    _idleTimer?.cancel();
    await _http.close();
    try {
      await _writer.close();
    } catch (error) {
      _log('activity log report failed: $error');
    }
    if (!_done.isCompleted) _done.complete();
  }
}
