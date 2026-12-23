/// Developer-machine side of the package: the log server and its commands.
///
/// This library has no Flutter imports, so it runs with plain `dart run`.
/// Do not import it from app code.
library;

export 'src/server/commands.dart'
    show initActivityLog, runWithActivityLog, serveActivityLog;
