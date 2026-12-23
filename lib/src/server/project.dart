import 'dart:io';

/// The app that depends on this package, found by walking up from [start].
/// The package's own folder is skipped, so running from inside it still
/// writes to the host app.
Directory? findHostApp(Directory start) {
  var dir = start.absolute;
  while (true) {
    final name = packageName(dir);
    if (name != null && name != 'activity_log') return dir;
    final parent = dir.parent;
    if (parent.path == dir.path) return null;
    dir = parent;
  }
}

/// The `name:` in [dir]'s pubspec, or null when there is none.
String? packageName(Directory dir) {
  final pubspec = File('${dir.path}/pubspec.yaml');
  if (!pubspec.existsSync()) return null;
  for (final line in pubspec.readAsLinesSync()) {
    if (!line.startsWith('name:')) continue;
    final value = line.substring('name:'.length).split('#').first.trim();
    return value.replaceAll(RegExp('["\']'), '');
  }
  return null;
}

/// `my_shop` becomes `My shop`.
String titleFromName(String name) {
  final words = name.replaceAll('_', ' ').trim();
  if (words.isEmpty) return 'Activity';
  return '${words[0].toUpperCase()}${words.substring(1)}';
}

/// Creates [name] inside [root] with its own `.gitignore`, so recorded data
/// is never committed, whatever the project's own ignore rules are.
Directory privateFolder(Directory root, String name) {
  final folder = Directory('${root.path}/$name')..createSync(recursive: true);
  final ignore = File('${folder.path}/.gitignore');
  if (!ignore.existsSync()) ignore.writeAsStringSync('*\n');
  return folder;
}

/// The `flutter` that owns the running `dart`, so FVM and side-by-side SDKs
/// keep using the version the project was started with.
String findFlutter({
  String? dartExecutable,
  bool? windows,
  bool Function(String path)? exists,
}) {
  final onWindows = windows ?? Platform.isWindows;
  final isThere = exists ?? (path) => File(path).existsSync();
  final dart = (dartExecutable ?? Platform.resolvedExecutable).replaceAll(
    r'\',
    '/',
  );
  final cache = dart.indexOf('/bin/cache/dart-sdk/');
  if (cache > 0) {
    final flutter =
        '${dart.substring(0, cache)}/bin/${onWindows ? 'flutter.bat' : 'flutter'}';
    if (isThere(flutter)) return flutter;
  }
  return onWindows ? 'flutter.bat' : 'flutter';
}
