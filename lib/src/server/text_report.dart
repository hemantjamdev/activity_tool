import 'dart:convert';

/// One activity line, laid out for reading in a text editor. [parts] are its
/// time, screen, kind, summary and, for some API calls, details as JSON.
String textEntry(List<String> parts) {
  final kind = switch (parts[2]) {
    'API' => 'API',
    'TAP' => 'Tap',
    'ERROR' => 'Error',
    _ => 'Screen',
  };
  final text = StringBuffer()
    ..write('  ${parts[0]}  ${kind.padRight(6)}  ${parts[3]}\n');
  if (parts.length < 5) return '$text';
  final Object? detail;
  try {
    detail = jsonDecode(parts.sublist(4).join('\t'));
  } on FormatException {
    return '$text';
  }
  if (detail is! Map) return '$text';
  const names = {
    'url': 'Address',
    'headers': 'Headers',
    'payload': 'Payload',
    'response': 'Response',
  };
  names.forEach((key, name) {
    final value = (detail as Map)[key];
    if (value == null) return;
    final shown = value is String
        ? value
        : const JsonEncoder.withIndent('  ').convert(value);
    text.write('      $name\n');
    for (final line in shown.split('\n')) {
      text.write('        $line\n');
    }
  });
  return '$text';
}
