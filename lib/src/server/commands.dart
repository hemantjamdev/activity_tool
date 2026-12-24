import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'config.dart';
import 'ide_files.dart';
import 'project.dart';
import 'server.dart';

const _notInApp =
    'Run this from a Flutter project that depends on activity_log.';

/// The caller exits next, which would drop output that is still buffered.
Future<int> _flushed(Future<int> command) async {
  final code = await command;
  await stdout.flush();
  await stderr.flush();
  return code;
}

Directory? _host() {
  final root = findHostApp(Directory.current);
  if (root == null) stderr.writeln(_notInApp);
  return root;
}

String _titleFor(Directory root, List<String> args) =>
    _option(args, '--title') ?? titleFromName(packageName(root) ?? '');

String? _option(List<String> args, String name) {
  for (var i = 0; i < args.length; i++) {
    if (args[i].startsWith('$name=')) return args[i].substring(name.length + 1);
    if (args[i] == name && i + 1 < args.length) return args[i + 1];
  }
  return null;
}

/// `dart run activity_log:serve [--title X] [--background | --stop]`
Future<int> serveActivityLog(List<String> args) =>
    _flushed(_serveCommand(args));

Future<int> _serveCommand(List<String> args) async {
  final root = _host();
  if (root == null) return 1;
  if (args.contains('--stop')) {
    final stopped = await LogServer.stop(ServerConfig.load(root));
    stdout.writeln(stopped ? 'Activity log stopped.' : 'It was not running.');
    return 0;
  }
  if (args.contains('--auto')) {
    final folder = Directory('${root.path}/activity-logs');
    // After the build has read it. See hook/build.dart.
    final marked = Future<void>.delayed(const Duration(seconds: 10), () {
      try {
        File('${root.path}/.dart_tool/activity_log/launch')
          ..writeAsStringSync('${DateTime.now()}')
          ..setLastModifiedSync(DateTime(2020));
      } on FileSystemException {
        // The project was cleaned or removed. The next build starts afresh.
      }
    });
    final code = await _serve(root, args, automatic: true, (line) {
      if (!folder.existsSync()) return;
      File(
        '${folder.path}/server.out',
      ).writeAsStringSync('$line\n', mode: FileMode.append);
    });
    await marked;
    return code;
  }
  if (args.contains('--child')) {
    final file = File(
      '${privateFolder(root, 'activity-logs').path}/server.out',
    );
    return _serve(root, args, (line) {
      file.writeAsStringSync('$line\n', mode: FileMode.append);
    });
  }
  if (args.contains('--background')) return _serveInBackground(root, args);
  return _serve(root, args, stdout.writeln);
}

Future<int> _serve(
  Directory root,
  List<String> args,
  void Function(String line) log, {
  bool automatic = false,
}) async {
  final LogServer? server;
  try {
    server = await LogServer.start(
      root,
      title: _titleFor(root, args),
      log: log,
      automatic: automatic,
    );
  } catch (error) {
    log('activity log could not start: $error');
    return 1;
  }
  if (server == null) {
    log('Activity log is already running for ${root.path}');
    return 0;
  }
  log('Activity log: ${root.path}/activity-logs/');
  log('Listening on port ${server.config.port}');
  final interrupts = ProcessSignal.sigint.watch().listen(
    (_) => server!.close(),
  );
  await server.done;
  await interrupts.cancel();
  return 0;
}

/// Returns once the server answers. Always succeeds, because a problem with
/// the log must not stop the IDE from launching the app.
Future<int> _serveInBackground(Directory root, List<String> args) async {
  // Saved first, because Flutter needs the file even if the server fails.
  final config = ServerConfig.load(root).copyWith(hosts: await lanAddresses());
  config.save(root);
  if (!await LogServer.isRunning(config)) {
    final packages = (await Isolate.packageConfig)?.toFilePath();
    await Process.start(
      Platform.resolvedExecutable,
      [
        if (packages != null) '--packages=$packages',
        Platform.script.toFilePath(),
        ...args.where((arg) => arg != '--background'),
        '--child',
      ],
      workingDirectory: root.path,
      mode: ProcessStartMode.detached,
    );
    final deadline = DateTime.now().add(const Duration(seconds: 20));
    // Reloaded each time, because the server may have to change the port.
    while (!await LogServer.isRunning(ServerConfig.load(root))) {
      if (DateTime.now().isAfter(deadline)) {
        stderr.writeln(
          'Activity log did not start. See activity-logs/server.out',
        );
        return 0;
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
  }
  stdout.writeln('Activity log: ${root.path}/activity-logs/');
  return 0;
}

/// `dart run activity_log:run [flutter run options]`
Future<int> runWithActivityLog(List<String> args) =>
    _flushed(_runCommand(args));

Future<int> _runCommand(List<String> args) async {
  final root = _host();
  if (root == null) return 1;
  LogServer? server;
  try {
    server = await LogServer.start(
      root,
      title: titleFromName(packageName(root) ?? ''),
      // Flutter owns this terminal.
      log: (_) {},
    );
    stdout.writeln('Activity log: ${root.path}/activity-logs/');
  } catch (error) {
    stderr.writeln('Activity log could not start: $error');
  }
  // Ctrl+C reaches Flutter too. Wait for it to finish instead of dying first.
  final interrupts = ProcessSignal.sigint.watch().listen((_) {});
  try {
    final hasConfig = File(
      '${root.path}/${ServerConfig.relativePath}',
    ).existsSync();
    final flutter = await Process.start(
      findFlutter(),
      [
        'run',
        if (hasConfig) '--dart-define-from-file=${ServerConfig.relativePath}',
        ...args,
      ],
      workingDirectory: root.path,
      mode: ProcessStartMode.inheritStdio,
      runInShell: Platform.isWindows,
    );
    return await flutter.exitCode;
  } on ProcessException catch (error) {
    stderr.writeln('Could not start flutter: ${error.message}');
    return 1;
  } finally {
    await interrupts.cancel();
    await server?.close();
  }
}

/// `dart run activity_log:init [--ide=vscode|android-studio]`
Future<int> initActivityLog(List<String> args) => _flushed(_initCommand(args));

Future<int> _initCommand(List<String> args) async {
  final root = _host();
  if (root == null) return 1;
  final ide = _option(args, '--ide');
  if (ide != null && ide != 'vscode' && ide != 'android-studio') {
    stderr.writeln('Unknown --ide "$ide". Use vscode or android-studio.');
    return 1;
  }
  ServerConfig.load(root).copyWith(hosts: await lanAddresses()).save(root);
  writeIdeFiles(
    root,
    vscode: ide != 'android-studio',
    androidStudio: ide != 'vscode',
    log: stdout.writeln,
  );
  return 0;
}
