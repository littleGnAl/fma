import 'dart:io';

import 'package:args/args.dart';

import 'src/server.dart';

/// Starts the local package server through its standalone command interface.
Future<int> runMiniAppServer(
  List<String> arguments, {
  StringSink? output,
  StringSink? errors,
}) async {
  final out = output ?? stdout;
  final err = errors ?? stderr;
  final parser = ArgParser()
    ..addOption('repository')
    ..addOption('port', defaultsTo: '8088')
    ..addFlag('help', abbr: 'h', negatable: false);
  try {
    final options = parser.parse(arguments);
    if (options.flag('help')) {
      out.writeln('mini_app_server [options]\n${parser.usage}');
      return 0;
    }
    if (options.rest.isNotEmpty) {
      throw const FormatException('Unexpected positional arguments.');
    }
    final directory = options.option('repository');
    if (directory == null || directory.isEmpty) {
      throw const FormatException('Specify --repository <directory>.');
    }
    final port = int.tryParse(options.option('port')!);
    if (port == null || port < 0 || port > 65535) {
      throw const FormatException('Invalid port.');
    }
    await serveRepository(Directory(directory).absolute, port, out);
    return 0;
  } on Object catch (error) {
    err.writeln('error: $error');
    return 1;
  }
}
