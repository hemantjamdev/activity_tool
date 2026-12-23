import 'dart:io';

import 'config.dart';

const _define = '--dart-define-from-file=${ServerConfig.relativePath}';

/// Adds Run setups that start the log server and then the app.
/// Files that already exist are never changed.
void writeIdeFiles(
  Directory root, {
  required bool vscode,
  required bool androidStudio,
  required void Function(String line) log,
}) {
  final files = {
    if (vscode) ...{
      '.vscode/tasks.json': _tasks,
      '.vscode/launch.json': _launch,
    },
    if (androidStudio) ...{
      'tool/activity_log.dart': _script,
      '.run/activity log server.run.xml': _serverRun,
      '.run/app with activity log.run.xml': _appRun,
    },
  };
  files.forEach((path, content) {
    final file = File('${root.path}/$path');
    if (!file.existsSync()) {
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(content);
      log('created $path');
    } else if (file.readAsStringSync() == content) {
      log('ready   $path');
    } else {
      log('kept    $path (yours). To use the log, merge this into it:');
      log(content);
    }
  });
}

const _tasks = '''
{
  "version": "2.0.0",
  "tasks": [
    {
      "label": "activity log",
      "type": "shell",
      "command": "dart run activity_log:serve --background",
      "problemMatcher": [],
      "presentation": { "reveal": "silent" }
    }
  ]
}
''';

const _launch =
    '''
{
  "version": "0.2.0",
  "configurations": [
    {
      "name": "App with activity log",
      "type": "dart",
      "request": "launch",
      "program": "lib/main.dart",
      "preLaunchTask": "activity log",
      "toolArgs": ["$_define"]
    }
  ]
}
''';

const _script = '''
// Started by the "app with activity log" run configuration.
import 'dart:io';

import 'package:activity_log/server.dart';

Future<void> main(List<String> args) async =>
    exit(await serveActivityLog(['--background', ...args]));
''';

const _serverRun = r'''
<component name="ProjectRunConfigurationManager">
  <configuration default="false" name="activity log server" type="DartCommandLineRunConfigurationType" factoryName="Dart Command Line Application">
    <option name="filePath" value="$PROJECT_DIR$/tool/activity_log.dart" />
    <option name="workingDirectory" value="$PROJECT_DIR$" />
    <method v="2" />
  </configuration>
</component>
''';

const _appRun =
    r'''
<component name="ProjectRunConfigurationManager">
  <configuration default="false" name="app with activity log" type="FlutterRunConfigurationType" factoryName="Flutter">
    <option name="additionalArgs" value="'''
    '$_define'
    r'''" />
    <option name="filePath" value="$PROJECT_DIR$/lib/main.dart" />
    <method v="2">
      <option name="RunConfigurationTask" enabled="true" run_configuration_name="activity log server" run_configuration_type="DartCommandLineRunConfigurationType" />
    </method>
  </configuration>
</component>
''';
