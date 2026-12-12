import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:mini_app_protocol/mini_app_protocol.dart';
import 'package:path/path.dart' as p;

import 'project.dart';

/// Runs a subprocess to check the toolchain, resolve dependencies, or compile.
///
/// [executable] is a program path or command name. [arguments] contains individual
/// arguments rather than a shell command string. The future completes with a
/// [ProcessResult] containing the exit code and decoded output when the process
/// exits. A nonzero exit code fails the build; failure to start the process can
/// complete the future with an error.
///
/// The runner controls the environment and working directory. It must produce
/// the files requested by each successful command before completing, because
/// later build steps read them.
typedef CommandRunner = Future<ProcessResult> Function(
  String executable,
  List<String> arguments,
);

final class BuildPlan {
  BuildPlan({
    required this.host,
    required this.modules,
    required this.mode,
    required this.output,
    required String flutterRoot,
  }) : toolchain = DdmToolchain(flutterRoot, mode) {
    if (modules.isEmpty) {
      throw const FormatException(
        'Specify at least one --module <project directory>.',
      );
    }
    final buildRoot = p.join(host.package.directory.path, 'build');
    if (!p.isWithin(buildRoot, output.path)) {
      throw const FormatException(
        'Build output must be a subdirectory of host/build.',
      );
    }
  }

  final HostConfiguration host;
  final List<DynamicModuleConfiguration> modules;
  final String mode;
  final Directory output;
  final DdmToolchain toolchain;

  List<String> _commonArguments(File packageConfig) => [
    '--target',
    'flutter',
    '--platform',
    toolchain.platform.path,
    '--packages',
    packageConfig.path,
    '-Ddart.vm.profile=false',
    '-Ddart.vm.product=${mode == 'release'}',
  ];

  List<List<String>> commands(Directory directory) => [
    [
      toolchain.aotRuntime.path,
      toolchain.genKernel.path,
      ..._commonArguments(host.package.packageConfig),
      '--no-aot',
      '--no-embed-sources',
      '--dynamic-interface',
      host.interface.path,
      '--output',
      p.join(directory.path, 'host.dill'),
      host.entrypoint.path,
    ],
    for (final module in modules)
      [
        toolchain.aotRuntime.path,
        toolchain.dart2bytecode.path,
        ..._commonArguments(module.package.packageConfig),
        '--import-dill',
        p.join(directory.path, 'host.dill'),
        '--validate',
        host.interface.path,
        '--bytecode-options=source-positions',
        '--prefix-library-uris',
        module.libraryPrefix,
        '--output',
        p.join(directory.path, 'modules', module.bytecodeFileName),
        module.entrypoint.path,
      ],
  ];

  Map<String, Object?> describe() => {
    'schemaVersion': 2,
    'host': host.package.name,
    'mode': mode,
    'output': output.path,
    'modules': modules
        .map((module) => module.toJson(host.package.directory))
        .toList(),
    'dependencyCommands': [
      for (final package in _packages) _pubGetCommand(package),
    ],
  };

  List<BuildPackage> get _packages => [
    host.package,
    ...modules.map((module) => module.package),
  ];

  List<String> _pubGetCommand(BuildPackage package) => [
    toolchain.dart.path,
    'pub',
    '--directory',
    package.directory.path,
    'get',
  ];

  Future<void> _prepareDependencies(CommandRunner run, StringSink log) async {
    for (final package in _packages) {
      log.writeln('Resolving dependencies for ${package.name}...');
      final command = _pubGetCommand(package);
      final result = await run(command.first, command.sublist(1));
      if (result.exitCode != 0) {
        throw ProcessException(
          command.first,
          command.sublist(1),
          '${result.stdout}\n${result.stderr}',
          result.exitCode,
        );
      }
      if (!package.packageConfig.existsSync()) {
        throw FormatException(
          'pub get did not produce package configuration for ${package.name}.',
        );
      }
    }
  }

  Future<void> execute({
    required CommandRunner run,
    required StringSink log,
    String? signingKey,
  }) async {
    if (modules.any((module) => module.miniApp != null) &&
        (signingKey == null || signingKey.isEmpty)) {
      throw const FormatException(
        'Set MINI_APP_DEV_SIGNING_KEY to sign development .fma packages.',
      );
    }
    final inputHashes = await toolchain.verify(run);
    _checkOutputOwnership();
    await _prepareDependencies(run, log);
    output.parent.createSync(recursive: true);
    final staging = output.parent.createTempSync('.mini-app-build-');
    try {
      Directory(p.join(staging.path, 'modules')).createSync();
      final commands = this.commands(staging);
      for (var index = 0; index < commands.length; index++) {
        final command = commands[index];
        log.writeln(
          index == 0
              ? 'Compiling host ${host.package.name}...'
              : 'Compiling ${modules[index - 1].package.name}...',
        );
        final result = await run(command.first, command.sublist(1));
        if (result.exitCode != 0) {
          throw ProcessException(
            command.first,
            command.sublist(1),
            '${result.stdout}\n${result.stderr}',
            result.exitCode,
          );
        }
      }
      final descriptor = {
        'schema': '1',
        'target': 'ios-$mode-ddm',
        'flutterRevision': DdmToolchain.flutterRevision,
        'dartRevision': DdmToolchain.dartRevision,
        ...inputHashes,
        'hostDillSha256': await hashFile(
          File(p.join(staging.path, 'host.dill')),
        ),
        'dynamicInterfaceSha256': await hashFile(host.interface),
        'packageConfigSha256': await hashFile(host.package.packageConfig),
        'dartVmProfile': 'false',
        'dartVmProduct': '${mode == 'release'}',
        'hostApiVersion': '$miniAppHostApiVersion',
      }.entries.map((entry) => '${entry.key}=${entry.value}\n').join();
      final runtimeId = 'sha256:${sha256Hex(utf8.encode(descriptor))}';
      File(p.join(staging.path, 'runtime_compatibility.txt'))
          .writeAsStringSync(descriptor);
      File(p.join(staging.path, 'runtime_id'))
          .writeAsStringSync('$runtimeId\n');
      await _writeRepository(staging, runtimeId, signingKey);
      final inventory = describe()
        ..remove('dependencyCommands')
        ..['generator'] = 'mini_app_tool'
        ..['runtimeId'] = runtimeId;
      File(p.join(staging.path, 'build.json')).writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(inventory),
      );
      _publish(staging);
      log.writeln('Built ${modules.length} dynamic modules: ${output.path}');
      log.writeln('Runtime compatibility ID: $runtimeId');
    } finally {
      if (staging.existsSync()) staging.deleteSync(recursive: true);
    }
  }

  void _checkOutputOwnership() {
    var ancestor = output.parent;
    while (!ancestor.existsSync()) {
      ancestor = ancestor.parent;
    }
    final actualRoot = host.package.directory.resolveSymbolicLinksSync();
    final actualAncestor = ancestor.resolveSymbolicLinksSync();
    final actualOutput = p.join(
      actualAncestor,
      p.relative(output.path, from: ancestor.path),
    );
    if (!p.isWithin(p.join(actualRoot, 'build'), actualOutput)) {
      throw const FormatException(
        'Output parent points outside the host build directory.',
      );
    }
    final type = FileSystemEntity.typeSync(output.path, followLinks: false);
    if (type == FileSystemEntityType.notFound) return;
    if (type != FileSystemEntityType.directory) {
      throw const FormatException('Output must not be a file or symlink.');
    }
    final marker = File(p.join(output.path, 'build.json'));
    if (!marker.existsSync()) {
      throw const FormatException(
        'Refusing to replace output without a mini_app_tool build.json.',
      );
    }
    final decoded = jsonDecode(marker.readAsStringSync());
    if (decoded is! Map ||
        decoded['generator'] != 'mini_app_tool' ||
        !const [1, 2].contains(decoded['schemaVersion'])) {
      throw const FormatException('Output is not owned by mini_app_tool.');
    }
  }

  void _publish(Directory staging) {
    Directory? previous;
    if (output.existsSync()) {
      previous = output.parent.createTempSync('.mini-app-previous-');
      output.renameSync(p.join(previous.path, 'output'));
    }
    try {
      staging.renameSync(output.path);
    } on Object {
      if (previous != null) {
        Directory(p.join(previous.path, 'output')).renameSync(output.path);
      }
      if (previous != null) previous.deleteSync();
      rethrow;
    }
    if (previous != null) previous.deleteSync(recursive: true);
  }

  Future<void> _writeRepository(
    Directory directory,
    String runtimeId,
    String? signingKey,
  ) async {
    final packaged = modules.where((module) => module.miniApp != null).toList();
    if (packaged.isEmpty) return;
    final repository = Directory(p.join(directory.path, 'repository'));
    Directory(p.join(repository.path, 'packages')).createSync(recursive: true);
    Directory(p.join(repository.path, 'releases')).createSync();
    final signer = DevHmacManifestSigner(utf8.encode(signingKey!));
    final releases = <String, Map<String, MiniAppPackageMetadata>>{};
    packaged.sort((a, b) => a.version.compareTo(b.version));
    for (final module in packaged) {
      final app = module.miniApp!;
      final version = module.version.toString();
      final bytecode = File(
        p.join(directory.path, 'modules', module.bytecodeFileName),
      ).readAsBytesSync();
      final assets = <String, Uint8List>{
        for (final entry in app.assets.entries)
          entry.key: entry.value.readAsBytesSync(),
      };
      final bytes = MiniAppPackageBuilder(signer: signer).build(
        manifest: MiniAppManifest(
          schemaVersion: 2,
          appId: app.appId,
          version: version,
          buildId: app.buildId,
          runtimeId: runtimeId,
          hostApiVersion: miniAppHostApiVersion,
          modules: {
            'main': MiniAppModuleManifest(
              file: 'modules/main.bytecode',
              sha256: '',
              size: 0,
              libraryPrefix: module.libraryPrefix,
            ),
          },
          assets: {
            for (final path in assets.keys)
              path: const MiniAppAssetManifest(sha256: '', size: 0),
          },
        ),
        modules: {'main': bytecode},
        assets: assets,
      );
      final hash = sha256Hex(bytes);
      MiniAppPackageVerifier(
        verifier: signer,
        expectedRuntimeId: runtimeId,
      ).verify(bytes, expectedPackageSha256: hash);
      final name = '${app.appId}-$version-$hash.fma';
      File(p.join(repository.path, 'packages', name)).writeAsBytesSync(bytes);
      (releases[app.appId] ??= {})[version] = MiniAppPackageMetadata(
        version: version,
        buildId: app.buildId,
        runtimeId: runtimeId,
        packageUrl: '../packages/$name',
        packageSha256: hash,
        packageSize: bytes.length,
      );
    }
    for (final app in releases.entries) {
      File(
        p.join(repository.path, 'releases', '${app.key}.versions.json'),
      ).writeAsStringSync(
        canonicalJsonEncode(
          MiniAppVersionCatalog(appId: app.key, releases: app.value).toJson(),
        ),
      );
    }
  }
}

final class DdmToolchain {
  DdmToolchain(String root, this.mode)
    : root = Directory(p.normalize(p.absolute(root)));
  static const flutterRevision = 'ca65e673b81f382debd360b837c0359597995119';
  static const dartRevision = 'c3c8164fe3982662b1118c56911e739644bcdcfe';
  static const _debugEngineHash =
      '6bd16b1552b921ca73b7bb9e65b459ca3d17691b5eb00142c01661ca93f27d92';
  static const _releaseEngineHash =
      '75b6c922cc5d0df9cb331d5bd65b02eb1bb3532972d138f4b6f2d7827d282dcf';
  final Directory root;
  final String mode;
  File file(String path) => File(p.join(root.path, path));
  File get dart => file('bin/cache/dart-sdk/bin/dart');
  File get aotRuntime => file('bin/cache/dart-sdk/bin/dartaotruntime');
  File get genKernel =>
      file('bin/cache/dart-sdk/bin/snapshots/gen_kernel_aot.dart.snapshot');
  File get dart2bytecode =>
      file('bin/cache/dart-sdk/bin/snapshots/dart2bytecode.dart.snapshot');
  File get platform => file(
    'bin/cache/artifacts/engine/common/flutter_patched_sdk/platform_strong.dill',
  );
  File get engine => file(
    mode == 'debug'
        ? 'bin/cache/artifacts/engine/ios/Flutter.xcframework/ios-arm64_x86_64-simulator/Flutter.framework/Flutter'
        : 'bin/cache/artifacts/engine/ios-release/Flutter.xcframework/ios-arm64/Flutter.framework/Flutter',
  );

  Future<Map<String, String>> verify(CommandRunner run) async {
    for (final input in [
      dart,
      aotRuntime,
      genKernel,
      dart2bytecode,
      platform,
      engine,
      file('DEPS'),
      file('bin/cache/engine.stamp'),
      file('bin/cache/dart-sdk/revision'),
    ]) {
      if (!input.existsSync()) {
        throw FormatException('Required build input not found: ${input.path}');
      }
    }
    final marker = File(p.join(root.parent.path, '.flutter-source-revision'));
    if (p.basename(root.path) == 'flutter' && marker.existsSync()) {
      if (marker.readAsStringSync().trim() != flutterRevision) {
        throw const FormatException(
          'Flutter source revision marker does not match the pinned toolchain.',
        );
      }
    } else {
      final result = await run('git', ['-C', root.path, 'rev-parse', 'HEAD']);
      if (result.exitCode != 0 ||
          result.stdout.toString().trim() != flutterRevision) {
        throw const FormatException(
          'Custom Flutter checkout must match the pinned revision.',
        );
      }
    }
    if (file('bin/cache/engine.stamp').readAsStringSync().trim() !=
            flutterRevision ||
        file('bin/cache/dart-sdk/revision').readAsStringSync().trim() !=
            dartRevision ||
        !file('DEPS')
            .readAsStringSync()
            .contains("'dart_revision': '$dartRevision'")) {
      throw const FormatException(
        'Flutter, Dart and Engine inputs do not match the pinned revisions.',
      );
    }
    final engineHash = await hashFile(engine);
    if (engineHash !=
        (mode == 'debug' ? _debugEngineHash : _releaseEngineHash)) {
      throw const FormatException(
        'The active Engine is not the pinned DDM artifact. Run tool/use_ios_ddm.sh first.',
      );
    }
    return {
      'engineSha256': engineHash,
      'platformDillSha256': await hashFile(platform),
      'genKernelSha256': await hashFile(genKernel),
      'dart2bytecodeSha256': await hashFile(dart2bytecode),
    };
  }
}

Future<String> hashFile(File file) async =>
    (await crypto.sha256.bind(file.openRead()).first).toString();
