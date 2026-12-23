import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'http_sink.dart';
import 'navigator_observer.dart';
import 'tap_recorder.dart';

/// Daily activity log for development and staging: screens, taps and API
/// calls.
///
/// The app only sends lines over the network. The log files are written on
/// the developer machine by:
///
/// ```bash
/// dart run activity_log:run
/// ```
///
/// Run that from the **host app** root (the project that depends on this
/// package). Files land in `<project>/activity-logs/`.
class ActivityLog {
  ActivityLog._({
    required bool enabled,
    required String Function(String route) screenName,
    required bool Function(Object? data)? isFailure,
    required String? Function(Object? data)? messageOf,
  }) : _enabled = enabled,
       _screenName = screenName,
       _isFailure = isFailure,
       _messageOf = messageOf,
       _sink = enabled ? ActivityLogSink() : null;

  static ActivityLog? _instance;

  /// Receives each line as it is written, for tests.
  @visibleForTesting
  static void Function(String line)? debugOnLine;

  final bool _enabled;
  final String Function(String route) _screenName;
  final bool Function(Object? data)? _isFailure;
  final String? Function(Object? data)? _messageOf;
  final ActivityLogSink? _sink;
  TapRecorder? _taps;
  String? _lastAutoTap;
  DateTime? _lastAutoTapAt;

  String _screen = 'App';
  String? _lastScreenSummary;
  DateTime? _lastScreenAt;

  /// Whether a logger was started with [enabled] true.
  static bool get isEnabled => _instance?._enabled ?? false;

  /// Body failure rule from [start], used by [ActivityLogInterceptor].
  static bool Function(Object? data)? get failureOf => _instance?._isFailure;

  /// Body message extractor from [start], used by [ActivityLogInterceptor].
  static String? Function(Object? data)? get messageOf => _instance?._messageOf;

  /// Starts recording.
  ///
  /// Defaults to on outside release builds. Pass [enabled] to also log in a
  /// staging release, or to force off.
  ///
  /// [routeLabels] maps route paths to screen names. [screenName] can supply
  /// dynamic names (for example the selected tab); an empty result falls
  /// through to [routeLabels], then to a title built from the path.
  ///
  /// [isFailure] / [messageOf] configure [ActivityLogInterceptor] and
  /// [ActivityLogClient], so you can add them with no arguments.
  ///
  /// [recordTaps] names and records every button the user taps. A label given
  /// to [tap] replaces the automatic one. Turn it off to record only those.
  static void start({
    bool? enabled,
    Map<String, String> routeLabels = const {},
    String Function(String route)? screenName,
    bool Function(Object? data)? isFailure,
    String? Function(Object? data)? messageOf,
    bool recordTaps = true,
  }) {
    final on = enabled ?? !kReleaseMode;
    _instance?.close();
    final labels = {
      for (final entry in routeLabels.entries) entry.key: entry.value.trim(),
    };
    final log = ActivityLog._(
      enabled: on,
      screenName: (route) {
        final custom = screenName?.call(route).trim() ?? '';
        if (custom.isNotEmpty) return custom;
        final label = labels[route]?.trim() ?? '';
        if (label.isNotEmpty) return label;
        return _titleFromPath(route);
      },
      isFailure: isFailure,
      messageOf: messageOf,
    );
    _instance = log;
    if (!on) return;
    log._write(kind: 'SCREEN', summary: 'App opened');
    final sends = log._sink?.isConfigured ?? false;
    if (recordTaps && (sends || debugOnLine != null)) {
      log._taps = TapRecorder(log._autoTap)..start();
    }
  }

  /// Navigator observer for `MaterialApp` / `CupertinoApp` / GoRouter.
  ///
  /// ```dart
  /// MaterialApp(
  ///   navigatorObservers: [ActivityLog.navigatorObserver()],
  /// )
  /// ```
  static NavigatorObserver navigatorObserver() =>
      ActivityLogNavigatorObserver();

  /// Records a button tap on the current screen. Ignored when recording is off.
  static void tap(String label) => _instance?._tap(label);

  /// Records a tab or section change that stays on the same route, and uses
  /// that name for the taps that follow.
  static void section(String label) => _instance?._section(label);

  /// Records a route change. A popup or sheet is noted without replacing the
  /// screen the user is on.
  ///
  /// GetX:
  /// ```dart
  /// routingCallback: (routing) {
  ///   if (routing == null) return;
  ///   ActivityLog.route(
  ///     location: routing.current,
  ///     isBack: routing.isBack == true,
  ///     isDialog: routing.isDialog == true,
  ///     isBottomSheet: routing.isBottomSheet == true,
  ///   );
  /// },
  /// ```
  static void route({
    required String location,
    bool isBack = false,
    bool isDialog = false,
    bool isBottomSheet = false,
  }) {
    _instance?._route(
      location: location,
      isBack: isBack,
      isDialog: isDialog,
      isBottomSheet: isBottomSheet,
    );
  }

  /// Appends [text] to `http-logs/` on the dev machine, newlines included.
  /// Ignored when recording is off. The phone cannot write that folder.
  static void httpBody(String text) {
    final body = text.trim();
    if (body.isEmpty) return;
    _instance?._sink?.appendHttp(body);
  }

  /// Records one finished API call, with secrets removed.
  static void recordExchange({
    required String method,
    required String path,
    required String url,
    required Map<String, Object?> headers,
    required Object? requestBody,
    required Object? responseBody,
    required int? statusCode,
    required int elapsedMs,
    required bool cancelled,
    required bool failed,
    String? message,
  }) {
    _instance?._recordExchange(
      method: method,
      path: path,
      url: url,
      headers: headers,
      requestBody: requestBody,
      responseBody: responseBody,
      statusCode: statusCode,
      elapsedMs: elapsedMs,
      cancelled: cancelled,
      failed: failed,
      message: message,
    );
  }

  void close() {
    _taps?.stop();
    _sink?.close();
  }

  void _tap(String label) {
    if (!_enabled) return;
    final name = label.trim();
    if (name.isEmpty) return;
    _taps?.discard();
    final at = _lastAutoTapAt;
    // Already written, because the same tap changed the screen first.
    if (name == _lastAutoTap &&
        at != null &&
        DateTime.now().difference(at) < const Duration(milliseconds: 500)) {
      _lastAutoTapAt = null;
      return;
    }
    _write(kind: 'TAP', summary: 'Tapped $name');
  }

  void _autoTap(String name) {
    _lastAutoTap = name;
    _lastAutoTapAt = DateTime.now();
    _write(kind: 'TAP', summary: 'Tapped $name');
  }

  void _section(String label) {
    if (!_enabled) return;
    final name = label.trim();
    if (name.isEmpty || name == _screen) return;
    _taps?.flush();
    _screen = name;
    _write(kind: 'SCREEN', summary: 'Opened $name');
  }

  void _route({
    required String location,
    required bool isBack,
    required bool isDialog,
    required bool isBottomSheet,
  }) {
    if (!_enabled) return;
    _taps?.flush();
    if (isDialog) {
      _write(kind: 'SCREEN', summary: 'Opened a popup');
      return;
    }
    if (isBottomSheet) {
      _write(kind: 'SCREEN', summary: 'Opened a sheet');
      return;
    }
    final current = location.trim();
    if (current.isEmpty) return;
    final name = _nameFor(current);
    if (name == _screen) return;
    _screen = name;
    _write(
      kind: 'SCREEN',
      summary: isBack ? 'Went back to $name' : 'Opened $name',
    );
  }

  void _recordExchange({
    required String method,
    required String path,
    required String url,
    required Map<String, Object?> headers,
    required Object? requestBody,
    required Object? responseBody,
    required int? statusCode,
    required int elapsedMs,
    required bool cancelled,
    required bool failed,
    String? message,
  }) {
    if (!_enabled) return;
    final call = '$method $path'.trim();
    final took = _took(elapsedMs);
    final note = message == null || message.isEmpty ? '' : ' — $message';
    final summary = switch ((cancelled, failed)) {
      (true, _) => '$call was cancelled after $took',
      (_, true) =>
        '$call failed${statusCode == null ? '' : ' ($statusCode)'} after $took$note',
      _ => '$call succeeded in $took$note',
    };
    _write(
      kind: failed ? 'ERROR' : 'API',
      summary: summary,
      detail: _detail(
        url: url,
        statusCode: statusCode,
        headers: headers,
        requestBody: requestBody,
        responseBody: responseBody,
      ),
    );
  }

  String _nameFor(String route) {
    final named = _screenName(route).trim();
    if (named.isNotEmpty) return named;
    return _titleFromPath(route);
  }

  static String _titleFromPath(String route) {
    final words = route
        .split('/')
        .where((part) => part.isNotEmpty)
        .join(' ')
        .replaceAll('-', ' ');
    if (words.isEmpty) return 'App';
    return words
        .split(' ')
        .map(
          (word) => word.isEmpty
              ? word
              : '${word[0].toUpperCase()}${word.substring(1)}',
        )
        .join(' ');
  }

  void _write({required String kind, required String summary, String? detail}) {
    final sink = _sink;
    if (!_enabled || sink == null) return;
    final now = DateTime.now();
    if (kind == 'SCREEN' &&
        summary == _lastScreenSummary &&
        _lastScreenAt != null &&
        now.difference(_lastScreenAt!) < const Duration(milliseconds: 400)) {
      return;
    }
    if (kind == 'SCREEN') {
      _lastScreenSummary = summary;
      _lastScreenAt = now;
    }
    final line = StringBuffer()
      ..write(_clock(now))
      ..write('\t')
      ..write(_screen.replaceAll('\t', ' '))
      ..write('\t')
      ..write(kind)
      ..write('\t')
      ..write(summary.replaceAll('\t', ' ').replaceAll('\n', ' '));
    if (detail != null && detail.isNotEmpty) {
      line
        ..write('\t')
        ..write(detail.replaceAll('\t', ' ').replaceAll('\n', ' '));
    }
    debugOnLine?.call(line.toString());
    sink.appendLine(line.toString());
  }

  String _clock(DateTime time) {
    final hour = time.hour.toString().padLeft(2, '0');
    final minute = time.minute.toString().padLeft(2, '0');
    final second = time.second.toString().padLeft(2, '0');
    return '$hour:$minute:$second';
  }

  String _took(int milliseconds) {
    if (milliseconds < 1000) return '$milliseconds ms';
    final seconds = milliseconds / 1000;
    final digits = seconds >= 10 ? 0 : 1;
    return '${seconds.toStringAsFixed(digits)} s';
  }

  String? _detail({
    required String url,
    required int? statusCode,
    required Map<String, Object?> headers,
    required Object? requestBody,
    required Object? responseBody,
  }) {
    try {
      return jsonEncode({
        'url': _safeUrl(url),
        'status': ?statusCode,
        'request': {
          'headers': _unwrap(_redact(headers)),
          'body': _unwrap(_redact(requestBody)),
        },
        'response': _unwrap(_redact(responseBody)),
      });
    } catch (error) {
      debugPrint('ActivityLog._detail failed: $error');
      return null;
    }
  }

  String _safeUrl(String raw) {
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.queryParameters.isEmpty) return raw;
    return uri
        .replace(
          queryParameters: {
            for (final entry in uri.queryParameters.entries)
              entry.key: _isSecret(entry.key) ? '••••' : entry.value,
          },
        )
        .toString();
  }

  Object? _unwrap(Object? data) {
    if (data is String) {
      final trimmed = data.trim();
      if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
        try {
          return _unwrap(jsonDecode(trimmed));
        } catch (_) {
          return data;
        }
      }
      return data;
    }
    if (data is Map) {
      return {
        for (final entry in data.entries)
          entry.key.toString(): _unwrap(entry.value),
      };
    }
    if (data is List) return [for (final item in data) _unwrap(item)];
    return data;
  }

  Object? _redact(Object? data) {
    if (data == null || data is num || data is bool) return data;
    if (data is String) {
      // Look inside JSON text too, or its secrets would be stored.
      final trimmed = data.trim();
      if (!trimmed.startsWith('{') && !trimmed.startsWith('[')) return data;
      try {
        return _redact(jsonDecode(trimmed));
      } on FormatException {
        return data;
      }
    }
    if (data is Uint8List) return '<${data.length} bytes>';
    if (data is Map) {
      return {
        for (final entry in data.entries)
          entry.key.toString(): _isSecret(entry.key.toString())
              ? '••••'
              : _redact(entry.value),
      };
    }
    if (data is Iterable) return [for (final item in data) _redact(item)];
    try {
      final json = (data as dynamic).toJson();
      return _redact(json);
    } catch (_) {
      return data.toString();
    }
  }

  bool _isSecret(String key) {
    final normalized = key.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    const exact = {
      'authorization',
      'cookie',
      'setcookie',
      'password',
      'token',
      'accesstoken',
      'refreshtoken',
      'cvv',
      'cvc',
      'cardnumber',
      'pan',
      'secret',
      'otp',
      'pin',
    };
    if (exact.contains(normalized)) return true;
    return normalized.contains('password') ||
        normalized.contains('token') ||
        normalized.contains('secret') ||
        normalized.contains('cardnumber');
  }
}

/// One line of at most 140 characters, or null when there is nothing to say.
String? shortMessage(String? raw) {
  final text = raw?.trim().replaceAll(RegExp(r'\s+'), ' ') ?? '';
  if (text.isEmpty) return null;
  return text.length <= 140 ? text : '${text.substring(0, 140)}…';
}
