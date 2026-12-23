// Uses the package as another project would: installs it in two new apps,
// runs both servers at once, then sends lines from Flutter code built with
// each app's settings. Run from the package root: dart run tool/e2e.dart
import 'dart:io';

final _windows = Platform.isWindows;

Future<void> main() async {
  final package = Directory.current.path.replaceAll(r'\', '/');
  final temp = Directory.systemTemp.createTempSync('activity_log_e2e');
  final apps = [
    for (final name in ['app_one', 'app_two'])
      Directory('${temp.path}/$name')..createSync(),
  ];
  var failed = false;
  try {
    for (final app in apps) {
      final name = app.path.split(RegExp(r'[/\\]')).last;
      File('${app.path}/pubspec.yaml').writeAsStringSync('''
name: $name
environment:
  sdk: ^3.11.4
dependencies:
  flutter:
    sdk: flutter
  activity_log:
    path: $package
dev_dependencies:
  flutter_test:
    sdk: flutter
''');
      Directory('${app.path}/test').createSync();
      File('${app.path}/test/send_test.dart').writeAsStringSync('''
import 'package:activity_log/activity_log.dart';
import 'package:flutter_test/flutter_test.dart';

void main() => test('send', () async {
  ActivityLog.start();
  ActivityLog.tap('$name');
  await Future<void>.delayed(const Duration(seconds: 2));
});
''');
      await _run('flutter', ['pub', 'get'], app);
    }
    // One start from each way the server can be launched.
    await _run('dart', ['run', 'activity_log:init'], apps[0]);
    await _run('dart', ['run', 'activity_log:serve', '--background'], apps[0]);
    await _run('dart', ['run', 'activity_log:init'], apps[1]);
    await _run('dart', ['tool/activity_log.dart'], apps[1]);
    await Future.wait([
      for (final app in apps)
        _run('flutter', [
          'test',
          '--no-pub',
          '--dart-define-from-file=activity-logs/.config.json',
        ], app),
    ]);
    for (final app in apps) {
      await _run('dart', ['run', 'activity_log:serve', '--stop'], app);
    }
    await Future<void>.delayed(const Duration(seconds: 1));
    for (final app in apps) {
      final name = app.path.split(RegExp(r'[/\\]')).last;
      final files = Directory(
        '${app.path}/activity-logs',
      ).listSync().whereType<File>();
      for (final type in ['.log', '.html']) {
        final text = files
            .singleWhere((file) => file.path.endsWith(type))
            .readAsStringSync();
        final other = name == 'app_one' ? 'app_two' : 'app_one';
        if (!text.contains('Tapped $name') || text.contains('Tapped $other')) {
          throw StateError('$name$type has the wrong lines:\n$text');
        }
      }
    }
    stdout.writeln('PASS: both projects wrote their own files');
  } catch (error) {
    failed = true;
    stderr.writeln('FAIL: $error');
    for (final app in apps) {
      final out = File('${app.path}/activity-logs/server.out');
      if (out.existsSync()) stderr.writeln(out.readAsStringSync());
      try {
        await _run('dart', ['run', 'activity_log:serve', '--stop'], app);
      } catch (_) {
        // It may never have started.
      }
    }
  } finally {
    try {
      temp.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows can hold a file for a moment. The system clears temp folders.
    }
  }
  await stdout.flush();
  await stderr.flush();
  exit(failed ? 1 : 0);
}

Future<void> _run(String command, List<String> args, Directory app) async {
  final result = await Process.run(
    command,
    args,
    workingDirectory: app.path,
    runInShell: _windows,
  );
  stdout.writeln('> $command ${args.join(' ')}\n${result.stdout}'.trimRight());
  if (result.exitCode != 0) {
    throw StateError('$command ${args.join(' ')}\n${result.stderr}');
  }
}
