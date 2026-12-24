import 'dart:io';

import 'package:hooks/hooks.dart';

/// Flutter runs this on the computer whenever it builds an app that uses the
/// package. It starts that project's log server, so that `flutter run` and
/// every IDE's Run button work with no setup.
///
/// It never fails the build: without a server the app only goes unrecorded.
Future<void> main(List<String> args) => build(args, (input, output) async {
  try {
    final shared = input.outputDirectoryShared.toFilePath();
    final end = shared.lastIndexOf('${Platform.pathSeparator}.dart_tool');
    if (end < 0) return;
    final root = shared.substring(0, end);
    // Flutter skips a hook until a file it depends on changes. The server
    // changes this one shortly after every launch. It is kept looking old,
    // because Flutter warns about files that change during a build.
    final marker = File(
      [
        root,
        '.dart_tool',
        'activity_log',
        'launch',
      ].join(Platform.pathSeparator),
    );
    if (!marker.existsSync()) marker.createSync(recursive: true);
    marker.setLastModifiedSync(DateTime(2020));
    output.dependencies.add(marker.uri);
    await Process.start(
      Platform.resolvedExecutable,
      [
        '--packages=$root/.dart_tool/package_config.json',
        input.packageRoot.resolve('bin/serve.dart').toFilePath(),
        '--auto',
      ],
      workingDirectory: root,
      mode: ProcessStartMode.detached,
    );
  } catch (error) {
    stderr.writeln('activity_log could not start its server: $error');
  }
});
