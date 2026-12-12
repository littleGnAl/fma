import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:path/path.dart' as p;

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

/// The compiler and engine inputs that define a compatible iOS DDM build.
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
    // A checked-out SDK must match Git even when an archive marker is nearby.
    final checkout =
        FileSystemEntity.typeSync(p.join(root.path, '.git')) !=
        FileSystemEntityType.notFound;
    if (!checkout &&
        p.basename(root.path) == 'flutter' &&
        marker.existsSync()) {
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
