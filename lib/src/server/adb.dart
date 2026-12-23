import 'dart:io';

/// Every place `adb` may be, best first.
///
/// The SDK in `android/local.properties` leads because it is the one Flutter
/// uses. A different `adb` can restart the daemon and drop the phone.
List<String> adbCandidates({
  required String os,
  required Map<String, String> environment,
  String? projectSdk,
}) {
  final windows = os == 'windows';
  final name = windows ? 'adb.exe' : 'adb';
  final home = environment[windows ? 'USERPROFILE' : 'HOME'];
  final localAppData =
      environment['LOCALAPPDATA'] ??
      (home == null ? null : '$home/AppData/Local');
  final sdks = [
    projectSdk,
    environment['ANDROID_HOME'],
    environment['ANDROID_SDK_ROOT'],
    if (windows && localAppData != null) '$localAppData/Android/Sdk',
    if (os == 'macos' && home != null) '$home/Library/Android/sdk',
    if (os == 'linux' && home != null) '$home/Android/Sdk',
  ];
  final path = environment['PATH'] ?? environment['Path'] ?? '';
  return [
    for (final sdk in sdks)
      if (sdk != null && sdk.isNotEmpty) '$sdk/platform-tools/$name',
    for (final folder in path.split(windows ? ';' : ':'))
      if (folder.isNotEmpty) '$folder/$name',
  ];
}

/// `sdk.dir` from `android/local.properties`, where Java escapes `:` and `\`.
String? projectAndroidSdk(Directory root) {
  final file = File('${root.path}/android/local.properties');
  if (!file.existsSync()) return null;
  for (final line in file.readAsLinesSync()) {
    final trimmed = line.trim();
    if (!trimmed.startsWith('sdk.dir=')) continue;
    final value = trimmed
        .substring('sdk.dir='.length)
        .replaceAllMapped(RegExp(r'\\(.)'), (match) => match[1]!);
    return value.isEmpty ? null : value;
  }
  return null;
}

/// Makes the computer's log port reachable as `127.0.0.1` on Android devices.
class AdbForwarder {
  AdbForwarder(this.root, this.port, this.log);

  final Directory root;
  final int port;
  final void Function(String line) log;

  final _ready = <String>{};
  final _failed = <String>{};
  String? _adb;
  bool _searched = false;
  bool _busy = false;

  /// Applies `adb reverse` to each attached device. Safe to call repeatedly.
  Future<void> forward() async {
    if (_busy) return;
    _busy = true;
    try {
      await _forward();
    } catch (error) {
      if (_failed.add('adb')) log('adb reverse failed: $error');
    } finally {
      _busy = false;
    }
  }

  Future<void> _forward() async {
    if (!_searched) {
      _searched = true;
      _adb = adbCandidates(
        os: Platform.operatingSystem,
        environment: Platform.environment,
        projectSdk: projectAndroidSdk(root),
      ).where((path) => File(path).existsSync()).firstOrNull;
      if (_adb == null) {
        log('adb was not found. Android phones must share this Wi-Fi.');
      }
    }
    final adb = _adb;
    if (adb == null) return;
    final result = await Process.run(adb, ['devices']);
    if (result.exitCode != 0) return;
    final attached = <String>{};
    for (final line in '${result.stdout}'.split('\n')) {
      final parts = line.trim().split(RegExp(r'\s+'));
      if (parts.length < 2 || parts[1] != 'device') continue;
      final device = parts[0];
      attached.add(device);
      final reverse = await Process.run(adb, [
        '-s',
        device,
        'reverse',
        'tcp:$port',
        'tcp:$port',
      ]);
      if (reverse.exitCode == 0) {
        _failed.remove(device);
        if (_ready.add(device)) {
          // The default buffer drops long HTTP bodies.
          await Process.run(adb, ['-s', device, 'logcat', '-G', '16M']);
          log('Android device $device is connected to the log');
        }
      } else if (_failed.add(device)) {
        log('adb reverse failed for $device: ${reverse.stderr}'.trim());
      }
    }
    _ready.retainAll(attached);
  }
}
