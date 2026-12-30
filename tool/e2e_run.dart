// Does what a new user does: creates an app, adds the package, calls
// ActivityLog.start() and uses plain `flutter run`. Run from the package root:
// dart run tool/e2e_run.dart [device]
import 'dart:async';
import 'dart:convert';
import 'dart:io';

Future<void> main(List<String> args) async {
  final os = Platform.operatingSystem;
  final device = args.isEmpty ? os : args.first;
  final platform = args.isEmpty ? os : 'ios';
  final windows = Platform.isWindows;
  final package = Directory.current.path.replaceAll(r'\', '/');
  final temp = Directory.systemTemp.createTempSync('activity log run ');
  // Different each time, so an earlier run's server is never reused.
  final name = 'plain_app_${DateTime.now().millisecondsSinceEpoch % 100000}';
  final app = Directory('${temp.path}/$name');
  var code = 1;
  final output = StringBuffer();
  Process? run;
  try {
    final created = await Process.run(
      'flutter',
      ['create', '--empty', '--platforms=$platform', name],
      workingDirectory: temp.path,
      runInShell: windows,
    );
    if (created.exitCode != 0) throw StateError('${created.stderr}');
    final pubspec = File('${app.path}/pubspec.yaml');
    pubspec.writeAsStringSync(
      pubspec
          .readAsStringSync()
          .replaceAll('\r\n', '\n')
          .replaceFirst(
            'dependencies:\n',
            'dependencies:\n  activity_log:\n    path: "$package"\n',
          ),
    );
    if (platform == 'ios') {
      // The template's minimum is older than new Xcode versions accept.
      final file = File('${app.path}/ios/Runner.xcodeproj/project.pbxproj');
      file.writeAsStringSync(
        file.readAsStringSync().replaceAll(
          'IPHONEOS_DEPLOYMENT_TARGET = 13.0',
          'IPHONEOS_DEPLOYMENT_TARGET = 15.0',
        ),
      );
    }
    if (platform == 'macos') {
      // The template's minimum is older than new Xcode versions accept.
      final project = File(
        '${app.path}/macos/Runner.xcodeproj/project.pbxproj',
      );
      project.writeAsStringSync(
        project.readAsStringSync().replaceAll(
          'MACOSX_DEPLOYMENT_TARGET = 10.15',
          'MACOSX_DEPLOYMENT_TARGET = 12.0',
        ),
      );
      // A sandboxed Mac app needs this for any network call.
      final file = File('${app.path}/macos/Runner/DebugProfile.entitlements');
      file.writeAsStringSync(
        file.readAsStringSync().replaceFirst(
          '<dict>',
          '<dict>\n<key>com.apple.security.network.client</key><true/>',
        ),
      );
    }
    File('${app.path}/lib/main.dart').writeAsStringSync('''
import 'package:activity_log/activity_log.dart';
import 'package:flutter/material.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  ActivityLog.start();
  runApp(const MaterialApp(home: Text('Hello')));
  ActivityLog.tap('Hello');
}
''');
    run = await Process.start(
      'flutter',
      ['run', '-d', device],
      workingDirectory: app.path,
      runInShell: windows,
    );
    for (final stream in [run.stdout, run.stderr]) {
      stream.transform(const Utf8Decoder(allowMalformed: true)).listen((text) {
        stdout.write(text);
        output.write(text);
      });
    }
    var ended = false;
    unawaited(run.exitCode.then((_) => ended = true));
    final end = DateTime.now().add(const Duration(minutes: 8));
    final logs = Directory('${app.path}/activity-logs');
    bool recorded() =>
        logs.existsSync() &&
        logs.listSync().whereType<File>().any(
          (file) =>
              file.path.endsWith('.log') &&
              file.readAsStringSync().contains('Tapped Hello'),
        );
    while (!recorded()) {
      if (ended) throw StateError('flutter run ended early');
      if (DateTime.now().isAfter(end)) throw StateError('Nothing was recorded');
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    stdout.writeln('\nPASS: plain flutter run recorded the app');
    code = 0;
  } catch (error) {
    stderr.writeln('\nFAIL: $error');
    if (Platform.environment.containsKey('GITHUB_ACTIONS')) {
      // Shown on the run's summary page, without opening the full log.
      final all = '$output';
      final last = all.length > 3000 ? all.substring(all.length - 3000) : all;
      final marker = File('${app.path}/.dart_tool/activity_log/launch');
      final text = '$error\nhook ran: ${marker.existsSync()}\n$last'
          .replaceAll('%', '%25')
          .replaceAll('\r', '')
          .replaceAll('\n', '%0A');
      stdout.writeln('::error::$text');
    }
  }
  run?.stdin.write('q');
  await run?.exitCode.timeout(
    const Duration(seconds: 20),
    onTimeout: () {
      run!.kill();
      return 0;
    },
  );
  await Process.run(
    'dart',
    ['run', 'activity_log:serve', '--stop'],
    workingDirectory: app.path,
    runInShell: windows,
  );
  try {
    temp.deleteSync(recursive: true);
  } on FileSystemException {
    // Windows can hold a file for a moment. The system clears temp folders.
  }
  exit(code);
}
