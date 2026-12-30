import 'package:activity_log/activity_log.dart';
// Still in Flutter, and the only one older supported versions have.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Taps are recorded from here on. `response` also keeps what the API sent.
  ActivityLog.start(response: true);
  runApp(const ExampleApp());
}

/// Records its calls. With Dio, add `ActivityLogInterceptor()` instead.
final http.Client client = ActivityLogClient();

class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    // Records screen changes.
    navigatorObservers: [ActivityLog.navigatorObserver()],
    home: const HomePage(),
  );
}

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Home')),
    body: Center(
      child: FilledButton(
        onPressed: () => Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => const ProductPage())),
        child: const Text('Open product'),
      ),
    ),
  );
}

class ProductPage extends StatefulWidget {
  const ProductPage({super.key});

  @override
  State<ProductPage> createState() => _ProductPageState();
}

class _ProductPageState extends State<ProductPage> {
  String _status = 'Not loaded';

  Future<void> _load() async {
    String status;
    try {
      final response = await client.get(
        Uri.parse('https://jsonplaceholder.typicode.com/posts/1'),
      );
      status = 'Status ${response.statusCode}';
    } on http.ClientException {
      status = 'Could not connect';
    }
    if (mounted) setState(() => _status = status);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Product')),
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(_status),
          const SizedBox(height: 16),
          FilledButton(onPressed: _load, child: const Text('Load')),
        ],
      ),
    ),
  );
}
