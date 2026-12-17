import 'dart:io';

import 'package:mini_app_server/mini_app_server.dart';

Future<void> main(List<String> arguments) async {
  exitCode = await runMiniAppServer(arguments);
}
