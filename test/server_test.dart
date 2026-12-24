import 'dart:convert';
import 'dart:io';

import 'package:activity_log/src/http_sink.dart';
import 'package:activity_log/src/server/adb.dart';
import 'package:activity_log/src/server/config.dart';
import 'package:activity_log/src/server/ide_files.dart';
import 'package:activity_log/src/server/log_writer.dart';
import 'package:activity_log/src/server/project.dart';
import 'package:activity_log/src/server/server.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory temp;
  final servers = <LogServer>[];

  setUp(() => temp = Directory.systemTemp.createTempSync('activity log '));
  tearDown(() async {
    for (final server in servers) {
      await server.close();
    }
    servers.clear();
    temp.deleteSync(recursive: true);
  });

  Directory project(String name) {
    final dir = Directory('${temp.path}/$name')..createSync();
    File('${dir.path}/pubspec.yaml').writeAsStringSync('name: $name\n');
    return dir;
  }

  Future<LogServer?> start(Directory root) async {
    final server = await LogServer.start(
      root,
      title: 'Test',
      log: (_) {},
      forwardAndroid: false,
    );
    if (server != null) servers.add(server);
    return server;
  }

  String logOf(Directory root) {
    final file = File(
      '${root.path}/activity-logs/activity-${dayName(DateTime.now())}.log',
    );
    return file.existsSync() ? file.readAsStringSync() : '';
  }

  Future<int> post(int port, String? token, String line) async {
    final client = HttpClient();
    try {
      final request = await client.post('127.0.0.1', port, '/log');
      if (token != null) request.headers.set('x-activity-log-token', token);
      request.write(line);
      return (await request.close()).statusCode;
    } finally {
      client.close();
    }
  }

  Future<void> until(bool Function() ready) async {
    for (var i = 0; i < 100 && !ready(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(ready(), isTrue);
  }

  test('two projects run together and keep their own lines', () async {
    final a = project('app_a');
    final b = project('app_b');
    final serverA = (await start(a))!;
    final serverB = (await start(b))!;
    expect(serverA.config.port, isNot(serverB.config.port));

    for (final (server, name) in [(serverA, 'from A'), (serverB, 'from B')]) {
      final sink = ActivityLogSink(
        port: server.config.port,
        token: server.config.token,
        lanHosts: '',
      );
      addTearDown(sink.close);
      sink.appendLine('10:00:00\tHome\tTAP\t$name');
    }
    await until(() => logOf(a).isNotEmpty && logOf(b).isNotEmpty);
    expect(logOf(a), '10:00:00\tHome\tTAP\tfrom A\n');
    expect(logOf(b), '10:00:00\tHome\tTAP\tfrom B\n');
    await serverA.close();
    expect(File(serverA.reportPath).readAsStringSync(), contains('from A'));
  });

  test(
    'moves to a free port when another program holds the saved one',
    () async {
      final root = project('app');
      final other = await HttpServer.bind(InternetAddress.anyIPv4, 0);
      addTearDown(() => other.close(force: true));
      other.listen((request) => request.response.close());
      ServerConfig(port: other.port, token: 'abc').save(root);

      final server = (await start(root))!;
      expect(server.config.port, isNot(other.port));
      expect(ServerConfig.load(root).port, server.config.port);
      expect(ServerConfig.load(root).token, 'abc');
    },
  );

  test('a second start of the same project reuses the first', () async {
    final root = project('app');
    expect(await start(root), isNotNull);
    expect(await start(root), isNull);
  });

  test('refuses lines without this project\'s token', () async {
    final root = project('app');
    final config = (await start(root))!.config;
    expect(await post(config.port, null, 'x'), HttpStatus.forbidden);
    expect(await post(config.port, 'wrong', 'x'), HttpStatus.forbidden);
    expect(logOf(root), isEmpty);
  });

  test('a stop request from another process ends the server', () async {
    final server = (await start(project('app')))!;
    expect(await LogServer.stop(server.config), isTrue);
    await server.done.timeout(const Duration(seconds: 5));
    expect(await LogServer.isRunning(server.config), isFalse);
  });

  test('overflow during a send drops only the oldest lines', () async {
    final received = <String>[];
    final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => http.close(force: true));
    http.listen((request) async {
      received.add(await utf8.decoder.bind(request).join());
      if (received.length == 1) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      request.response.statusCode = HttpStatus.noContent;
      await request.response.close();
    });
    final sink = ActivityLogSink(port: http.port, token: 't', lanHosts: '');
    addTearDown(sink.close);
    sink.appendLine('0');
    await until(() => received.isNotEmpty);
    for (var i = 1; i <= 400; i++) {
      sink.appendLine('$i');
    }
    await until(() => received.contains('400'));
    expect(received, [for (var i = 0; i <= 400; i++) '$i']);
  });

  test('an app built without the settings sends nothing', () {
    final sink = ActivityLogSink(port: 0, token: '', lanHosts: '');
    expect(sink.isConfigured, isFalse);
    sink
      ..appendLine('x')
      ..close();
  });

  test('a damaged settings file is replaced', () {
    final root = project('app');
    privateFolder(root, 'activity-logs');
    File(
      '${root.path}/${ServerConfig.relativePath}',
    ).writeAsStringSync('{oops');
    expect(ServerConfig.load(root).token, isNotEmpty);
  });

  test('looks for adb where each system installs it', () {
    expect(
      adbCandidates(
        os: 'windows',
        environment: {
          'LOCALAPPDATA': r'C:\Users\me\AppData\Local',
          'Path': r'C:\tools;D:\bin',
        },
      ),
      [
        r'C:\Users\me\AppData\Local/Android/Sdk/platform-tools/adb.exe',
        r'C:\tools/adb.exe',
        r'D:\bin/adb.exe',
      ],
    );
    expect(adbCandidates(os: 'linux', environment: {'HOME': '/home/me'}), [
      '/home/me/Android/Sdk/platform-tools/adb',
    ]);
    expect(
      adbCandidates(
        os: 'macos',
        environment: {'HOME': '/Users/me'},
        projectSdk: '/sdk',
      ),
      [
        '/sdk/platform-tools/adb',
        '/Users/me/Library/Android/sdk/platform-tools/adb',
      ],
    );
  });

  test('reads a Windows sdk.dir', () {
    final root = project('app');
    Directory('${root.path}/android').createSync();
    File(
      '${root.path}/android/local.properties',
    ).writeAsStringSync('sdk.dir=C\\:\\\\Users\\\\me\\\\Sdk\r\n');
    expect(projectAndroidSdk(root), r'C:\Users\me\Sdk');
  });

  test('uses the flutter that owns the running dart', () {
    expect(
      findFlutter(
        dartExecutable: r'C:\flutter\bin\cache\dart-sdk\bin\dart.exe',
        windows: true,
        exists: (_) => true,
      ),
      'C:/flutter/bin/flutter.bat',
    );
    expect(
      findFlutter(
        dartExecutable: '/usr/bin/dart',
        windows: false,
        exists: (_) => true,
      ),
      'flutter',
    );
  });

  test('ranks Wi-Fi addresses and ignores public ones', () {
    expect(
      rankAddresses(['8.8.8.8', '172.20.0.1', '10.0.0.4', '192.168.1.20']),
      ['192.168.1.20', '10.0.0.4', '172.20.0.1'],
    );
  });

  test('never changes an IDE file that already exists', () {
    final root = project('app');
    final launch = File('${root.path}/.vscode/launch.json');
    launch.parent.createSync();
    launch.writeAsStringSync('mine');
    writeIdeFiles(root, vscode: true, androidStudio: true, log: (_) {});
    expect(launch.readAsStringSync(), 'mine');
    expect(File('${root.path}/.vscode/tasks.json').existsSync(), isTrue);
    expect(File('${root.path}/tool/activity_log.dart').existsSync(), isTrue);
  });
}
