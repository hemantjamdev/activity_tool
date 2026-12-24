/// The local ports a project's log server may use, in order of preference.
///
/// Both sides work them out from the project's name, so a normal
/// `flutter run` needs no settings. Below the ranges operating systems hand
/// out for outgoing connections.
List<int> projectPorts(String project) {
  var hash = 0;
  for (final unit in project.codeUnits) {
    hash = (hash * 31 + unit) & 0x3fffffff;
  }
  return [for (var i = 0; i < 3; i++) 20000 + (hash + i) % 10000];
}
