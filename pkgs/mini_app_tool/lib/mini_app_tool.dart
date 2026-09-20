import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:path/path.dart' as p;

import 'src/build.dart';
import 'src/server.dart';
import 'src/workspace.dart';

export 'src/build.dart' show CommandRunner;

/// Command interface shared by the executable and embedding/test callers.
Future<int> runMiniAppTool(
  List<String> arguments, {
  StringSink? output,
  StringSink? errors,
  CommandRunner? runCommand,
  Map<String, String>? environment,
}) async {
  final out = output ?? stdout;
  final err = errors ?? stderr;
  final env = environment ?? Platform.environment;
  final parser = ArgParser()
    ..addOption('workspace', defaultsTo: '.')
    ..addOption('host')
    ..addMultiOption('group')
    ..addOption('mode', defaultsTo: 'debug', allowed: ['debug', 'release'])
    ..addOption('flutter-root')
    ..addOption('output')
    ..addOption('entrypoint')
    ..addOption('interface')
    ..addOption('repository')
    ..addOption('port', defaultsTo: '8088')
    ..addFlag('dry-run', negatable: false)
    ..addFlag('help', abbr: 'h', negatable: false);
  try {
    final options = parser.parse(arguments);
    if (options.flag('help') || options.rest.isEmpty) {
      out.writeln(
        'mini_app_tool <list|build|serve> [options]\n${parser.usage}',
      );
      return 0;
    }
    if (options.rest.length != 1)
      throw const FormatException('Expected one command.');
    final command = options.rest.single;
    if (command == 'serve') {
      final directory = options.option('repository');
      if (directory == null)
        throw const FormatException('serve requires --repository.');
      final port = int.tryParse(options.option('port')!);
      if (port == null || port < 0 || port > 65535)
        throw const FormatException('Invalid port.');
      await serveRepository(Directory(directory).absolute, port, out);
      return 0;
    }
    if (command != 'list' && command != 'build')
      throw FormatException('Unknown command: $command');
    final workspace = BuildWorkspace.load(options.option('workspace')!);
    final hostPath = options.option('host');
    final host = hostPath == null
        ? null
        : workspace.host(
            hostPath,
            entrypoint: options.option('entrypoint'),
            interface: options.option('interface'),
          );
    final groups = options.multiOption('group').toSet();
    final modules = workspace.modules(
      groups.isEmpty ? host?.groups ?? {} : groups,
    );
    if (command == 'list') {
      out.writeln(
        const JsonEncoder.withIndent('  ').convert({
          'modules': modules
              .map((module) => module.toJson(workspace.root))
              .toList(),
        }),
      );
      return 0;
    }
    if (host == null)
      throw const FormatException(
        'build requires --host <workspace package path>.',
      );
    final mode = options.option('mode')!;
    final plan = BuildPlan(
      workspace: workspace,
      host: host,
      modules: modules,
      mode: mode,
      output: Directory(
        p.normalize(
          p.absolute(
            workspace.root.path,
            options.option('output') ??
                'build/mini_apps/${host.package.name}/$mode',
          ),
        ),
      ),
      flutterRoot: p.absolute(
        workspace.root.path,
        options.option('flutter-root') ?? env['FLUTTER_ROOT'] ?? 'flutter',
      ),
    );
    if (options.flag('dry-run')) {
      out.writeln(const JsonEncoder.withIndent('  ').convert(plan.describe()));
    } else {
      await plan.execute(
        run: runCommand ?? Process.run,
        log: out,
        signingKey: env['MINI_APP_DEV_SIGNING_KEY'],
      );
    }
    return 0;
  } on Object catch (error) {
    err.writeln('error: $error');
    return 1;
  }
}
