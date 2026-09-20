import 'dart:io';

import 'package:mini_app_tool/mini_app_tool.dart';

Future<void> main(List<String> arguments) async {
  exitCode = await runMiniAppTool(arguments);
}
