import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:path/path.dart' as p;

import 'src/build.dart';
import 'src/server.dart';
import 'src/project.dart';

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
    ..addOption('host')
    ..addMultiOption('module', splitCommas: false)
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
    final hostPath = options.option('host');
    final host = hostPath == null
        ? null
        : HostConfiguration(
            BuildPackage.load(hostPath),
            entrypoint: options.option('entrypoint'),
            interface: options.option('interface'),
          );
    final modulePaths = options.multiOption('module');
    if (modulePaths.isEmpty)
      throw const FormatException(
        'Specify at least one --module <project directory>.',
      );
    final modules = loadModules(modulePaths);
    if (command == 'list') {
      out.writeln(
        const JsonEncoder.withIndent('  ').convert({
          'modules': modules
              .map(
                (module) =>
                    module.toJson(host?.package.directory ?? Directory.current),
              )
              .toList(),
        }),
      );
      return 0;
    }
    if (host == null)
      throw const FormatException('build requires --host <project directory>.');
    final mode = options.option('mode')!;
    final plan = BuildPlan(
      host: host,
      modules: modules,
      mode: mode,
      output: Directory(
        p.normalize(
          p.absolute(
            host.package.directory.path,
            options.option('output') ?? 'build/mini_apps/$mode',
          ),
        ),
      ),
      flutterRoot: p.absolute(
        options.option('flutter-root') ??
            env['FLUTTER_ROOT'] ??
            p.join(p.dirname(Platform.resolvedExecutable), '../../../..'),
      ),
    );
    if (options.flag('dry-run')) {
      out.writeln(const JsonEncoder.withIndent('  ').convert(plan.describe()));
    } else {
      await plan.execute(
        run:
            runCommand ??
            (executable, arguments) => Process.run(
              executable,
              arguments,
              environment: {...env, 'FLUTTER_ROOT': plan.toolchain.root.path},
            ),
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
