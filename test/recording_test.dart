import 'dart:async';
import 'dart:convert';

import 'package:activity_log/activity_log.dart';
// Still in Flutter, and the only one older supported versions have.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  final lines = <String>[];
  List<String> summaries() => [
    for (final line in lines) line.split('\t').sublist(1, 4).join(' | '),
  ];

  void begin({bool recordTaps = true}) {
    lines.clear();
    ActivityLog.debugOnLine = lines.add;
    ActivityLog.start(
      recordTaps: recordTaps,
      request: true,
      header: true,
      payload: true,
      response: true,
      isFailure: (body) => body is Map && body['success'] == false,
      messageOf: (body) => body is Map ? body['message'] as String? : null,
    );
    lines.clear();
  }

  tearDown(() {
    ActivityLog.start(enabled: false);
    ActivityLog.debugOnLine = null;
  });

  Future<void> show(WidgetTester tester, Widget body) => tester.pumpWidget(
    MaterialApp(
      navigatorObservers: [ActivityLog.navigatorObserver()],
      home: Scaffold(body: Center(child: body)),
    ),
  );

  group('taps', () {
    testWidgets('names common buttons with no setup', (tester) async {
      begin();
      await show(
        tester,
        Column(
          children: [
            ElevatedButton(onPressed: () {}, child: const Text('Pay now')),
            IconButton(
              tooltip: 'Close',
              onPressed: () {},
              icon: const Icon(Icons.close),
            ),
            GestureDetector(
              onTap: () {},
              child: const SizedBox(width: 90, height: 40, child: Text('Card')),
            ),
            ListTile(title: const Text('Hotel'), onTap: () {}),
            InkWell(
              key: const ValueKey('share_button'),
              onTap: () {},
              child: const Icon(Icons.share),
            ),
          ],
        ),
      );
      lines.clear();
      await tester.tap(find.text('Pay now'));
      await tester.tap(find.byIcon(Icons.close));
      await tester.tap(find.text('Card'));
      await tester.tap(find.text('Hotel'));
      await tester.tap(find.byIcon(Icons.share));
      await tester.pumpAndSettle();
      expect(
        [for (final line in lines) line.split('\t')[3]],
        [
          'Tapped Pay now',
          'Tapped Close',
          'Tapped Card',
          'Tapped Hotel',
          'Tapped share_button',
        ],
      );
    });

    testWidgets('ignores scrolls, disabled buttons and empty space', (
      tester,
    ) async {
      begin();
      await tester.pumpWidget(
        MaterialApp(
          home: GestureDetector(
            onTap: () {},
            child: Scaffold(
              body: ListView(
                children: [
                  const ElevatedButton(onPressed: null, child: Text('Off')),
                  ElevatedButton(onPressed: () {}, child: const Text('On')),
                  const SizedBox(height: 2000),
                ],
              ),
            ),
          ),
        ),
      );
      lines.clear();
      await tester.tap(find.text('Off'));
      await tester.drag(find.text('On'), const Offset(0, -100));
      await tester.tapAt(const Offset(400, 500));
      await tester.pumpAndSettle();
      expect(summaries(), isEmpty);
    });

    testWidgets('a label from the app replaces the automatic one', (
      tester,
    ) async {
      begin();
      await show(
        tester,
        ElevatedButton(
          onPressed: () => ActivityLog.tap('Checkout'),
          child: const Text('Go'),
        ),
      );
      lines.clear();
      await tester.tap(find.text('Go'));
      await tester.pumpAndSettle();
      expect([for (final l in lines) l.split('\t')[3]], ['Tapped Checkout']);
    });

    testWidgets('never records typed text or PIN digits', (tester) async {
      begin();
      await show(
        tester,
        Column(
          children: [
            const TextField(decoration: InputDecoration(labelText: 'Email')),
            TextButton(onPressed: () {}, child: const Text('7')),
          ],
        ),
      );
      await tester.enterText(find.byType(TextField), 'me@private.test');
      await tester.pumpAndSettle();
      lines.clear();
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      await tester.tap(find.text('7'));
      await tester.pumpAndSettle();
      expect(
        [for (final line in lines) line.split('\t')[3]],
        ['Tapped Email field', 'Tapped a number key'],
      );
    });

    testWidgets('records a button that opens a dialog, and its buttons', (
      tester,
    ) async {
      begin();
      await show(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (context) => AlertDialog(
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Delete it'),
                  ),
                ],
              ),
            ),
            child: const Text('Delete'),
          ),
        ),
      );
      lines.clear();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete it'));
      await tester.pumpAndSettle();
      expect(
        [for (final line in lines) line.split('\t')[3]],
        ['Tapped Delete', 'Tapped Delete it'],
      );
    });

    testWidgets('can be turned off', (tester) async {
      begin(recordTaps: false);
      await show(
        tester,
        ElevatedButton(onPressed: () {}, child: const Text('Go')),
      );
      lines.clear();
      await tester.tap(find.text('Go'));
      await tester.pumpAndSettle();
      expect(lines, isEmpty);
    });
  });

  testWidgets('unnamed screens use their widget, after the tap that opened '
      'them', (tester) async {
    begin();
    await show(
      tester,
      Builder(
        builder: (context) => ElevatedButton(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute<void>(builder: (_) => const ProductPage()),
          ),
          child: const Text('View'),
        ),
      ),
    );
    ActivityLog.route(location: '/home');
    lines.clear();
    await tester.tap(find.text('View'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(summaries(), [
      'Home | TAP | Tapped View',
      'Product Page | SCREEN | Opened Product Page',
      'Product Page | TAP | Tapped Back',
      'App | SCREEN | Went back to App',
    ]);
  });

  testWidgets('a tap that opens a named route comes before the screen', (
    tester,
  ) async {
    begin();
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [ActivityLog.navigatorObserver()],
        routes: {
          '/': (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () => Navigator.pushNamed(context, '/cart'),
              child: const Text('Cart'),
            ),
          ),
          '/cart': (_) => const Scaffold(),
        },
      ),
    );
    lines.clear();
    await tester.tap(find.text('Cart'));
    await tester.pumpAndSettle();
    expect(summaries(), [
      'App | TAP | Tapped Cart',
      'Cart | SCREEN | Opened Cart',
    ]);
  });

  test('a route is named without its query', () {
    begin();
    ActivityLog.route(location: '/reset-password?token=SECRET');
    expect(summaries(), ['Reset Password | SCREEN | Opened Reset Password']);
    expect(lines.single, isNot(contains('SECRET')));
  });

  test('hides secrets in headers, plain text and long text', () {
    begin();
    void send(Object? body) => ActivityLog.recordExchange(
      method: 'POST',
      path: 'login',
      url: 'https://x.test/login?api_key=SECRET',
      headers: {'X-Api-Key': 'SECRET', 'accept': 'text/plain'},
      requestBody: body,
      responseBody: null,
      statusCode: 200,
      elapsedMs: 1,
      cancelled: false,
      failed: false,
    );
    send('password=SECRET&user=asha');
    expect(lines.last, contains('user=asha'));
    expect(lines.last, contains('text/plain'));
    send('user=asha&pwd=SECRET&note=${'x' * 50000}');
    expect(lines.last, contains('characters)'));
    expect(lines.last.length, lessThan(5000));
    expect(lines.join(), isNot(contains('SECRET')));
  });

  group('http client', () {
    test('records a call and hides its secrets', () async {
      begin();
      final client = ActivityLogClient(
        inner: MockClient(
          (_) async => http.Response(
            '{"message":"Welcome","token":"SECRET1"}',
            200,
            headers: {'content-type': 'application/json'},
          ),
        ),
      );
      final response = await client.post(
        Uri.parse('https://x.test/v1/login?token=SECRET2'),
        headers: {'authorization': 'SECRET3'},
        body: {'user': 'a', 'password': 'SECRET4'},
      );
      expect(response.body, contains('SECRET1'));
      expect(lines.single, contains('POST v1/login succeeded in'));
      expect(lines.single, contains('Welcome'));
      expect(lines.single, isNot(contains('SECRET')));
    });

    test(
      'records failures from the status, the body and the network',
      () async {
        begin();
        final client = ActivityLogClient(
          inner: MockClient((request) async {
            return switch (request.url.path) {
              '/status' => http.Response('no', 404),
              '/body' => http.Response('{"success":false}', 200),
              _ => throw http.ClientException('down'),
            };
          }),
        );
        await client.get(Uri.parse('https://x.test/status'));
        await client.get(Uri.parse('https://x.test/body'));
        await expectLater(
          client.get(Uri.parse('https://x.test/net')),
          throwsA(isA<http.ClientException>()),
        );
        expect([
          for (final l in lines) l.split('\t')[2],
        ], List.filled(3, 'ERROR'));
        expect(lines.last, contains('Could not connect'));
      },
    );

    test('passes a stream through as it arrives, and lets it stop', () async {
      begin();
      var stopped = false;
      final source = StreamController<List<int>>(
        onCancel: () => stopped = true,
      );
      final client = ActivityLogClient(
        inner: MockClient.streaming(
          (_, _) async => http.StreamedResponse(source.stream, 200),
        ),
      );
      final response = await client.send(
        http.Request('GET', Uri.parse('https://x.test/events')),
      );
      final first = Completer<String>();
      final listener = response.stream
          .transform(utf8.decoder)
          .listen(first.complete);
      source.add(utf8.encode('one'));
      expect(await first.future, 'one');
      expect(lines, isEmpty);
      await listener.cancel();
      expect(stopped, isTrue);
      expect(lines.single, contains('was cancelled'));
    });

    test('records top-level calls inside runWithClient', () async {
      begin();
      await http.runWithClient(
        () => http.get(Uri.parse('https://x.test/top')),
        () => ActivityLogClient(
          inner: MockClient((_) async => http.Response('ok', 200)),
        ),
      );
      expect(lines.single, contains('GET top succeeded'));
    });
  });
}

class ProductPage extends StatelessWidget {
  const ProductPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar());
}
