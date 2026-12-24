import 'dart:io';

import 'package:activity_log/activity_log.dart';
import 'package:activity_log/src/activity_log.dart' show hideSecrets;
import 'package:activity_log/src/http_sink.dart';
import 'package:activity_log/src/ports.dart';
import 'package:activity_log/src/server/log_writer.dart';
import 'package:activity_log/src/server/server.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory temp;
  setUp(() => temp = Directory.systemTemp.createTempSync('activity log '));
  tearDown(() => temp.deleteSync(recursive: true));

  Directory project(String folder, String name) {
    final dir = Directory('${temp.path}/$folder')..createSync();
    File('${dir.path}/pubspec.yaml').writeAsStringSync('name: $name\n');
    return dir;
  }

  Future<LogServer> start(Directory root) async {
    final server = (await LogServer.start(
      root,
      title: 'Test',
      log: (_) {},
      forwardAndroid: false,
      automatic: true,
    ))!;
    addTearDown(server.close);
    return server;
  }

  File logOf(Directory root) => File(
    '${root.path}/activity-logs/activity-${dayName(DateTime.now())}.log',
  );

  Future<int> post(int port, Map<String, String> headers) async {
    final client = HttpClient();
    try {
      final request = await client.post('127.0.0.1', port, '/log');
      headers.forEach(request.headers.set);
      request.write('10:00:00\tHome\tTAP\tonce');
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

  test('an app with no settings finds its own server', () async {
    final root = project('one', 'auto_one');
    await start(root);
    await start(project('two', 'auto_two'));
    expect(Directory('${root.path}/activity-logs').existsSync(), isFalse);

    final sink = ActivityLogSink(
      port: 0,
      token: '',
      projects: ['shared_tools', 'auto_one'],
    );
    addTearDown(sink.close);
    sink.appendLine('10:00:00\tHome\tTAP\thello');
    await until(() => logOf(root).existsSync());
    await until(() => logOf(root).readAsStringSync().contains('hello'));
    expect(logOf(project('two', 'auto_two')).existsSync(), isFalse);
  });

  test('the copy of a project launched last gets the log', () async {
    final first = await start(project('old', 'auto_same'));
    final root = project('new', 'auto_same');
    final second = await start(root);
    await first.done.timeout(const Duration(seconds: 5));
    expect(projectPorts('auto_same'), contains(second.config.port));
  });

  test('a line sent again is written once', () async {
    final root = project('app', 'auto_again');
    final port = (await start(root)).config.port;
    final headers = {
      'x-activity-log-project': 'auto_again',
      'x-activity-log-id': 'a-1',
    };
    expect(await post(port, headers), HttpStatus.noContent);
    expect(await post(port, headers), HttpStatus.noContent);
    expect(logOf(root).readAsLinesSync(), hasLength(1));
  });

  test('refuses another project and unnamed callers', () async {
    final port = (await start(project('app', 'auto_mine'))).config.port;
    expect(await post(port, {}), HttpStatus.forbidden);
    expect(
      await post(port, {'x-activity-log-project': 'other'}),
      HttpStatus.forbidden,
    );
  });

  test('finds the running app wherever start is called', () {
    // From a GetX binding, `main` is not in the trace at all.
    expect(
      ActivityLog.projectsIn(
        '''
#0      ActivityLog.start (package:activity_log/src/activity_log.dart:90:1)
#1      ActivityLogSetup.start (package:my_app/src/setup.dart:40:17)
#2      InitialBinding.dependencies (package:my_app/initial_binding.dart:9:22)
#3      GetMaterialApp.build (package:get/get_navigation/app.dart:230:22)
#4      StatelessElement.build (package:flutter/src/widgets/framework.dart:5:1)''',
      ),
      ['my_app'],
    );
    // From a shared package, both are tried.
    expect(
      ActivityLog.projectsIn('''
#1      setUpLogging (package:shared_tools/logging.dart:5:3)
#2      main (package:my_app/main.dart:8:15)'''),
      ['shared_tools', 'my_app'],
    );
    expect(ActivityLog.projectsIn('#0 main (file:///a/b.dart:1:1)'), isEmpty);
  });

  test('a mistake in the app\'s own function never reaches the app', () {
    addTearDown(() => ActivityLog.start(enabled: false));
    ActivityLog.start(
      enabled: true,
      screenName: (_) => throw StateError('mistake'),
    );
    ActivityLog.route(location: '/home');
    ActivityLog.tap('Search');
  });

  test('secrets are hidden in printed HTTP', () {
    final text = hideSecrets(
      '''
GET https://x.com/a?token=abc123&page=2
Authorization: Bearer abc123
{"accessToken": "abc123", "password" : "a\\"bc123", "otp": 123, "name": "Asha"}''',
    );
    expect(text, isNot(contains('123')));
    expect(text, allOf(contains('page=2'), contains('"name": "Asha"')));
  });

  test('API details are stored only when asked for', () {
    final lines = <String>[];
    ActivityLog.debugOnLine = lines.add;
    addTearDown(() {
      ActivityLog.debugOnLine = null;
      ActivityLog.start(enabled: false);
    });
    String call() {
      ActivityLog.recordExchange(
        method: 'POST',
        path: 'login',
        url: 'https://x.com/login?page=1',
        headers: {'language': 'en'},
        requestBody: {'user': 'asha'},
        responseBody: {'city': 'Pune'},
        statusCode: 200,
        elapsedMs: 5,
        cancelled: false,
        failed: false,
      );
      return lines.last;
    }

    const marks = ['page=1', 'language', 'asha', 'Pune'];
    List<String> stored() {
      final line = call();
      return [
        for (final mark in marks)
          if (line.contains(mark)) mark,
      ];
    }

    ActivityLog.start(recordTaps: false);
    expect(call().split('\t').skip(1), [
      'App',
      'API',
      'POST login succeeded in 5 ms',
    ]);
    ActivityLog.start(recordTaps: false, request: true);
    expect(stored(), ['page=1']);
    ActivityLog.start(recordTaps: false, header: true);
    expect(stored(), ['language']);
    ActivityLog.start(recordTaps: false, payload: true);
    expect(stored(), ['asha']);
    ActivityLog.start(recordTaps: false, response: true);
    expect(stored(), ['Pune']);
  });

  test('without the page, the day is one text file by screen', () async {
    final root = project('app', 'auto_text');
    await start(root);
    final sink = ActivityLogSink(
      port: 0,
      token: '',
      projects: ['auto_text'],
      enableUI: false,
    );
    addTearDown(sink.close);
    sink
      ..appendLine('10:00:00\tHome\tSCREEN\tOpened Home')
      ..appendLine('10:00:02\tHome\tTAP\tTapped Cars')
      ..appendLine('10:00:03\tCars\tSCREEN\tOpened Cars')
      ..appendLine(
        '10:00:04\tCars\tERROR\tPOST car/search failed (404) after 1.4 s\t'
        '{"status":404,"payload":{"city":"Pune"}}',
      );
    final day = dayName(DateTime.now());
    final file = File('${root.path}/activity-logs/activity-$day.txt');
    await until(() => file.existsSync());
    await until(() => file.readAsStringSync().contains('Pune'));
    expect(file.readAsStringSync(), '''
Test activity, $day

Home
  10:00:00  Screen  Opened Home
  10:00:02  Tap     Tapped Cars

Cars
  10:00:03  Screen  Opened Cars
  10:00:04  Error   POST car/search failed (404) after 1.4 s
      Payload
        {
          "city": "Pune"
        }
''');
    final names = [
      for (final entity in Directory('${root.path}/activity-logs').listSync())
        entity.path,
    ];
    expect(names.where((name) => name.endsWith('.html')), isEmpty);
    expect(names.where((name) => name.endsWith('.log')), isEmpty);
  });

  test('a large response is shortened', () {
    final lines = <String>[];
    ActivityLog.debugOnLine = lines.add;
    addTearDown(() {
      ActivityLog.debugOnLine = null;
      ActivityLog.start(enabled: false);
    });
    ActivityLog.start(enabled: true, recordTaps: false, response: true);
    ActivityLog.recordExchange(
      method: 'GET',
      path: 'items',
      url: 'https://x.com/items',
      headers: {},
      requestBody: null,
      responseBody: [for (var i = 0; i < 5000; i++) 'item $i'],
      statusCode: 200,
      elapsedMs: 1,
      cancelled: false,
      failed: false,
    );
    expect(lines.last.length, lessThan(2000));
    expect(lines.last, contains('4970 more'));
  });
}
