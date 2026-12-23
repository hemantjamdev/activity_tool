import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'adb.dart';
import 'config.dart';
import 'log_writer.dart';
import 'project.dart';

const _tokenHeader = 'x-activity-log-token';

/// Receives lines from one project's app and writes them to its folder.
class LogServer {
  LogServer._(this.config, this._http, this._writer, this._root, this._log);

  final ServerConfig config;
  final HttpServer _http;
  final LogWriter _writer;
  final Directory _root;
  final void Function(String line) _log;
  Timer? _adbTimer;
  final _done = Completer<void>();

  /// Completes after [close], including a stop request from another process.
  Future<void> get done => _done.future;

  String get reportPath => _writer.reportFile(dayName(DateTime.now()));

  /// Starts a server for [root], or returns null when this project already
  /// has one. A port held by anything else is replaced with a free one.
  static Future<LogServer?> start(
    Directory root, {
    required String title,
    required void Function(String line) log,
    bool forwardAndroid = true,
  }) async {
    var config = ServerConfig.load(root).copyWith(hosts: await lanAddresses());
    HttpServer? http;
    for (var attempt = 0; http == null; attempt++) {
      if (await isRunning(config)) {
        config.save(root);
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
          port: 20000 + (config.port - 20000 + 1) % 10000,
        );
      }
    }
    try {
      config.save(root);
      final writer = LogWriter(
        privateFolder(root, 'activity-logs'),
        title,
        log,
      );
      await writer.ensureDay(dayName(DateTime.now()));
      writer.watchDay();
      final server = LogServer._(config, http, writer, root, log);
      http.listen(server._handle);
      if (forwardAndroid) {
        final adb = AdbForwarder(root, config.port, log);
        server._adbTimer = Timer.periodic(
          const Duration(seconds: 2),
          (_) => adb.forward(),
        );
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
      _ask(config, 'GET', '/health');

  /// Asks this project's running server to stop.
  static Future<bool> stop(ServerConfig config) =>
      _ask(config, 'POST', '/stop');

  static Future<bool> _ask(
    ServerConfig config,
    String method,
    String path,
  ) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 1);
    try {
      final request = await client.open(method, '127.0.0.1', config.port, path);
      request.headers.set(_tokenHeader, config.token);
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

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    var stopping = false;
    try {
      if (request.headers.value(_tokenHeader) != config.token) {
        response.statusCode = HttpStatus.forbidden;
      } else {
        response.statusCode = HttpStatus.noContent;
        switch ((request.method, request.uri.path)) {
          case ('GET', '/health'):
            break;
          case ('POST', '/log'):
            final body = await utf8.decoder.bind(request).join();
            final line = body.replaceAll(RegExp(r'[\r\n]+'), ' ').trim();
            if (line.isNotEmpty) await _writer.append(line);
          case ('POST', '/http'):
            await appendHttpLog(_root, await utf8.decoder.bind(request).join());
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
    await _http.close();
    try {
      await _writer.close();
    } catch (error) {
      _log('activity log report failed: $error');
    }
    if (!_done.isCompleted) _done.complete();
  }
}
