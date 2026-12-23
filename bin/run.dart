import 'dart:io';

import 'package:activity_log/server.dart';

Future<void> main(List<String> args) async =>
    exit(await runWithActivityLog(args));
