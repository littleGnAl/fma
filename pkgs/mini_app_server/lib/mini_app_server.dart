import 'dart:io';

import 'package:args/args.dart';

import 'src/server.dart';

/// Serves a local development package repository on IPv4 loopback.
///
/// [arguments] excludes the executable name. `--repository` is required; relative
/// paths resolve from the current directory. Catalogs are loaded from
/// `releases/*.versions.json` at startup; referenced files are served from
/// `packages/`.
/// `--port` defaults to `8088`; `0` requests an available port. `--help` prints
/// usage without starting a server.
///
/// Apps start unpublished. `POST /_admin/<appId>/active?version=<version>` selects
/// a cataloged version. Publication state is kept in memory and resets on restart.
///
/// [output] defaults to [stdout] and receives usage, readiness, and request
/// failures. [errors] defaults to [stderr] and receives caught command or server
/// loop failures. Neither sink is flushed or closed.
///
/// Writes `READY http://127.0.0.1:<port>/` to [output] after binding. The future
/// remains pending while serving requests, so awaiting it does not signal
/// readiness. There is no shutdown handle; callers that need lifecycle control
/// can run the executable in a separate process.
///
/// Returns `0` for help or when the request stream ends, or `1` after reporting
/// a caught failure to [errors]. The caller can use the result as an exit code;
/// this function does not exit the process.
Future<int> runMiniAppServer(
  List<String> arguments, {
  StringSink? output,
  StringSink? errors,
}) async {
  final out = output ?? stdout;
  final err = errors ?? stderr;
  final parser = ArgParser()
    ..addOption(
      'repository',
      valueHelp: 'dir',
      help: 'Repository containing releases/ and packages/ (required).',
    )
    ..addOption(
      'port',
      defaultsTo: '8088',
      help: 'IPv4 loopback port. Use 0 for an available port.',
    )
    ..addFlag('help', abbr: 'h', negatable: false, help: 'Show usage.');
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
