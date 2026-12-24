import 'dart:async';
import 'dart:io';

import 'project.dart';
import 'report.dart';
import 'text_report.dart';

/// Writes one project's day, one change at a time: a `.log` and its `.html`
/// page, or a single `.txt` when the app turned the page off.
class LogWriter {
  LogWriter(this.folder, this.title, this.log);

  final Directory folder;
  final String title;
  final void Function(String line) log;
  Future<void> _pending = Future<void>.value();
  Timer? _reportTimer;
  Timer? _dayTimer;

  /// How long the last page took to build. Pages of a long day take longer,
  /// so they are rebuilt less often.
  Duration _buildTime = Duration.zero;

  /// Calendar day of the log this process last created or flushed.
  String? _ensuredDay;

  String logFile(String day) => '${folder.path}/activity-$day.log';

  String textFile(String day) => '${folder.path}/activity-$day.txt';

  String reportFile(String day) => '${folder.path}/activity-$day.html';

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
      // No page has been started, so there is none to finish.
      if (_ensuredDay == null) return;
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
      if (_reportTimer?.isActive ?? false) return;
      final wait = _buildTime * 10;
      const least = Duration(seconds: 1);
      _reportTimer = Timer(wait > least ? wait : least, () {
        unawaited(_flushQueued(day));
      });
    });
  }

  /// The day and screen of the last text line, to know when to add a heading.
  (String, String)? _lastText;

  /// Adds [line] to the day's text file, without a page.
  Future<void> appendText(String line) {
    final day = dayName(DateTime.now());
    return _enqueue(() async {
      final parts = line.split('\t');
      if (parts.length < 4) return;
      privateFolder(folder.parent, 'activity-logs');
      final file = File(textFile(day));
      final here = (day, parts[1]);
      final text = StringBuffer();
      if (!file.existsSync()) {
        text.write('$title activity, $day\n');
        log('  text: ${file.path}');
      }
      if (_lastText != here) text.write('\n${parts[1]}\n');
      text.write(textEntry(parts));
      await file.writeAsString('$text', mode: FileMode.append, flush: true);
      _lastText = here;
      log('${parts[0]}  ${parts[1]}  ${parts[2]}  ${parts[3]}');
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
    privateFolder(folder.parent, 'activity-logs');
    if (!file.existsSync()) await file.writeAsString('', flush: true);
    await _flushReport(day);
    _ensuredDay = day;
  }

  Future<void> _flushReport(String day) async {
    final clock = Stopwatch()..start();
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
    _buildTime = clock.elapsed;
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
