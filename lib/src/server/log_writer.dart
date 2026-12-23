import 'dart:async';
import 'dart:io';

import 'project.dart';
import 'report.dart';

/// Writes one project's daily `.log` and `.html`, one change at a time.
class LogWriter {
  LogWriter(this.folder, this.title, this.log);

  final Directory folder;
  final String title;
  final void Function(String line) log;
  Future<void> _pending = Future<void>.value();
  Timer? _reportTimer;
  Timer? _dayTimer;

  /// Calendar day of the log this process last created or flushed.
  String? _ensuredDay;

  String logFile(String day) => '${folder.path}/activity-$day.log';

  String reportFile(String day) => '${folder.path}/activity-$day.html';

  /// Creates [day]'s log when it is missing, then writes that day's HTML.
  /// A log that already has lines is left as it is.
  Future<void> ensureDay(String day) => _enqueue(() => _ensureDay(day));

  /// Flushes the ensured day's HTML. Used on quit, after any queued write.
  Future<void> close() {
    _dayTimer?.cancel();
    _reportTimer?.cancel();
    return _enqueue(() async {
      final day = _ensuredDay;
      if (day == null) return;
      await _flushReport(day);
    });
  }

  /// Notices a new calendar day within 30 seconds, including after sleep or
  /// a wall-clock change. The check shares the write queue with [append].
  void watchDay() {
    _dayTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      final day = dayName(DateTime.now());
      unawaited(_adoptDay(day));
    });
  }

  /// The day is this computer's clock at the moment the line arrives, not when the
  /// queued write later runs.
  Future<void> append(String line) {
    final day = dayName(DateTime.now());
    return _enqueue(() async {
      final rolled = await _adopt(day);
      if (rolled) _show(day);
      await File(
        logFile(day),
      ).writeAsString('$line\n', mode: FileMode.append, flush: true);
      final parts = line.split('\t');
      if (parts.length >= 4) {
        log('${parts[0]}  ${parts[1]}  ${parts[2]}  ${parts[3]}');
      }
      _reportTimer?.cancel();
      _reportTimer = Timer(const Duration(seconds: 1), () {
        unawaited(_flushQueued(day));
      });
    });
  }

  Future<void> _flushQueued(String day) async {
    try {
      await _enqueue(() => _flushReport(day));
    } catch (error) {
      log('activity log report failed: $error');
    }
  }

  Future<void> _adoptDay(String day) async {
    try {
      await _enqueue(() async {
        final rolled = await _adopt(day);
        if (rolled) _show(day);
      });
    } catch (error) {
      log('activity log day roll failed: $error');
    }
  }

  /// Moves from the ensured day to [day]. Returns whether a previous day was
  /// flushed. The HTML timer for a line stays bound to the day that line was
  /// received, so a late flush cannot publish it into the next report.
  Future<bool> _adopt(String day) async {
    final previous = _ensuredDay;
    if (previous == day) return false;
    _reportTimer?.cancel();
    if (previous != null) await _flushReport(previous);
    await _ensureDay(day);
    return previous != null;
  }

  Future<void> _ensureDay(String day) async {
    final file = File(logFile(day));
    if (!file.existsSync()) await file.writeAsString('', flush: true);
    await _flushReport(day);
    _ensuredDay = day;
  }

  Future<void> _flushReport(String day) async {
    final file = File(logFile(day));
    final lines = file.existsSync()
        ? await file.readAsLines()
        : const <String>[];
    final report = reportFile(day);
    final html = buildActivityReport(day, file.path, lines, title);
    final temp = File('$report.tmp');
    await temp.writeAsString(html, flush: true);
    try {
      await temp.rename(report);
    } on FileSystemException {
      // Windows refuses to replace a file another program has open.
      await File(report).writeAsString(html, flush: true);
      await temp.delete();
    }
  }

  void _show(String day) {
    log('  page: ${reportFile(day)}');
    log('  text: ${logFile(day)}');
  }

  Future<void> _enqueue(Future<void> Function() action) {
    final done = Completer<void>();
    _pending = _pending.then((_) async {
      try {
        await action();
        done.complete();
      } catch (error, stack) {
        done.completeError(error, stack);
      }
    });
    return done.future;
  }
}

/// Full pretty HTTP blocks. Kept out of the activity page so a long
/// search body is not cut down to a few lines.
Future<void> appendHttpLog(Directory root, String body) async {
  final text = body.replaceAll('\r\n', '\n').trim();
  if (text.isEmpty) return;
  final folder = privateFolder(root, 'http-logs');
  final file = File('${folder.path}/http-${dayName(DateTime.now())}.log');
  await file.writeAsString('$text\n\n', mode: FileMode.append, flush: true);
}

/// `2026-12-23`, in local time.
String dayName(DateTime time) {
  final month = time.month.toString().padLeft(2, '0');
  final day = time.day.toString().padLeft(2, '0');
  return '${time.year}-$month-$day';
}
