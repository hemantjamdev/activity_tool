import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../ports.dart';
import 'project.dart';

/// Where one project's server listens, shared with the app at build time.
///
/// Saved as `activity-logs/.config.json`. Its keys are Dart define names, so
/// the same file is passed to Flutter as `--dart-define-from-file`.
class ServerConfig {
  const ServerConfig({
    required this.port,
    required this.token,
    this.hosts = const [],
  });

  /// Path from the project root, always with `/` so IDE files are portable.
  static const relativePath = 'activity-logs/.config.json';

  final int port;

  /// Proves a line comes from this project's app.
  final String token;

  /// This computer's network addresses, for a phone on the same Wi-Fi.
  final List<String> hosts;

  /// The saved settings, or new ones when none are saved or they are damaged.
  static ServerConfig load(Directory root) {
    final ports = projectPorts(packageName(root) ?? '');
    final file = File('${root.path}/$relativePath');
    if (file.existsSync()) {
      try {
        final data = jsonDecode(file.readAsStringSync()) as Map;
        final port = int.parse('${data['ACTIVITY_LOG_PORT']}');
        final token = '${data['ACTIVITY_LOG_TOKEN'] ?? ''}';
        if (port > 0 && port < 65536 && token.isNotEmpty) {
          return ServerConfig(
            // The app looks only at these when it has no settings.
            port: ports.contains(port) ? port : ports.first,
            token: token,
            hosts: '${data['ACTIVITY_LOG_HOST'] ?? ''}'
                .split(',')
                .where((host) => host.isNotEmpty)
                .toList(),
          );
        }
      } catch (_) {
        // Damaged by hand or a half-finished write: replaced below.
      }
    }
    final random = Random.secure();
    return ServerConfig(
      port: ports.first,
      token: [
        for (var i = 0; i < 16; i++)
          random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ].join(),
    );
  }

  ServerConfig copyWith({int? port, List<String>? hosts}) => ServerConfig(
    port: port ?? this.port,
    token: token,
    hosts: hosts ?? this.hosts,
  );

  /// Writes the file only when it changed, so Flutter does not rebuild.
  void save(Directory root) {
    privateFolder(root, 'activity-logs');
    final file = File('${root.path}/$relativePath');
    final text = const JsonEncoder.withIndent('  ').convert({
      'ACTIVITY_LOG_PORT': '$port',
      'ACTIVITY_LOG_TOKEN': token,
      'ACTIVITY_LOG_HOST': hosts.join(','),
    });
    if (file.existsSync() && file.readAsStringSync() == '$text\n') return;
    file.writeAsStringSync('$text\n', flush: true);
  }
}

/// This computer's addresses on the local network, most likely Wi-Fi first.
Future<List<String>> lanAddresses() async {
  try {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    );
    final virtual = RegExp(
      'docker|veth|vethernet|virtualbox|vmware|vmnet|bridge|br-|utun|tun',
      caseSensitive: false,
    );
    return rankAddresses([
      for (final interface in interfaces)
        if (!virtual.hasMatch(interface.name))
          for (final address in interface.addresses) address.address,
    ]);
  } catch (_) {
    return const [];
  }
}

/// Keeps at most three private addresses, in a stable order.
List<String> rankAddresses(List<String> addresses) {
  int rank(String address) {
    if (address.startsWith('192.168.')) return 0;
    if (address.startsWith('10.')) return 1;
    final parts = address.split('.');
    final second = parts.length == 4 ? int.tryParse(parts[1]) ?? 0 : 0;
    if (parts.first == '172' && second >= 16 && second <= 31) return 2;
    return 9;
  }

  final usable = addresses.toSet().where((a) => rank(a) < 9).toList()
    ..sort((a, b) {
      final byRank = rank(a).compareTo(rank(b));
      return byRank != 0 ? byRank : a.compareTo(b);
    });
  return usable.take(3).toList();
}
