import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:path/path.dart' as p;

import 'src/build.dart';
import 'src/project.dart';

export 'src/build.dart' show CommandRunner;

/// Builds MiniApps, or prints usage or a dry-run plan.
///
/// [arguments] excludes the executable name. `build` requires `--host` and at
/// least one `--module`; `--help` or no command prints usage. `build --dry-run`
/// reads configuration and prints a JSON plan without resolving dependencies,
/// compiling, or writing output files.
///
/// [output] defaults to [stdout] and receives usage, build progress, or the plan.
/// [errors] defaults to [stderr] and receives caught failures. Neither sink is
/// flushed or closed.
///
/// [environment] defaults to [Platform.environment] and supplies `FLUTTER_ROOT`
/// and `MINI_APP_DEV_SIGNING_KEY`. `--flutter-root` overrides `FLUTTER_ROOT`.
/// The default runner overlays these values on the parent environment and sets
/// `FLUTTER_ROOT` to the resolved toolchain path.
///
/// [runCommand] replaces subprocess execution for toolchain checks, `pub get`,
/// and compilation. A custom runner controls its subprocess environment and must
/// produce the files needed by later build steps.
///
/// Returns `0` on success, or `1` after reporting a caught failure to [errors].
/// The caller can use the result as an exit code; this function does not exit
/// the process.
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
    ..addFlag('dry-run', negatable: false)
    ..addFlag('help', abbr: 'h', negatable: false);
  try {
    final options = parser.parse(arguments);
    if (options.flag('help') || options.rest.isEmpty) {
      out.writeln('mini_app_tool build [options]\n${parser.usage}');
      return 0;
    }
    if (options.rest.length != 1) {
      throw const FormatException('Expected one command.');
    }
    final command = options.rest.single;
    if (command != 'build') throw FormatException('Unknown command: $command');
    final hostPath = options.option('host');
    if (hostPath == null) {
      throw const FormatException('build requires --host <project directory>.');
    }
    final host = HostConfiguration(
      BuildPackage.load(hostPath),
      entrypoint: options.option('entrypoint'),
      interface: options.option('interface'),
    );
    final modulePaths = options.multiOption('module');
    if (modulePaths.isEmpty) {
      throw const FormatException(
        'Specify at least one --module <project directory>.',
      );
    }
    final modules = loadModules(modulePaths);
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
