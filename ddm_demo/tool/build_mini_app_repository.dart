import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mini_app_protocol/mini_app_protocol.dart';

void main() {
  final demoRoot = File.fromUri(Platform.script).parent.parent;
  final moduleRoot = Directory('${demoRoot.path}/build/mini_app_modules');
  final repository = Directory('${demoRoot.path}/build/mini_app_repository');
  final packageDirectory = Directory('${repository.path}/packages')
    ..createSync(recursive: true);
  final releaseDirectory = Directory('${repository.path}/releases')
    ..createSync(recursive: true);
  final runtimeId = _requiredEnvironment('MINI_APP_RUNTIME_ID');
  if (!runtimeId.startsWith('sha256:') || runtimeId.length != 71) {
    throw StateError('MINI_APP_RUNTIME_ID must be a SHA-256 fingerprint.');
  }
  final signingKey = utf8.encode(
    _requiredEnvironment('MINI_APP_DEV_SIGNING_KEY'),
  );
  final signer = DevHmacManifestSigner(signingKey);

  final releases = <String, Object?>{};
  for (final specification in <_VersionSpecification>[
    _VersionSpecification(
      version: _requiredEnvironment('MINI_APP_HELLO_V1_VERSION'),
      buildId: _requiredEnvironment('MINI_APP_HELLO_V1_BUILD_ID'),
      moduleFileName: _requiredEnvironment('MINI_APP_HELLO_V1_MODULE_FILE'),
      assetMessage: _requiredEnvironment('MINI_APP_HELLO_V1_ASSET_MESSAGE'),
      libraryPrefix: _requiredEnvironment('MINI_APP_HELLO_V1_LIBRARY_PREFIX'),
    ),
    _VersionSpecification(
      version: _requiredEnvironment('MINI_APP_HELLO_V2_VERSION'),
      buildId: _requiredEnvironment('MINI_APP_HELLO_V2_BUILD_ID'),
      moduleFileName: _requiredEnvironment('MINI_APP_HELLO_V2_MODULE_FILE'),
      assetMessage: _requiredEnvironment('MINI_APP_HELLO_V2_ASSET_MESSAGE'),
      libraryPrefix: _requiredEnvironment('MINI_APP_HELLO_V2_LIBRARY_PREFIX'),
    ),
  ]) {
    final bytecodeFile = File(
      '${moduleRoot.path}/${specification.moduleFileName}',
    );
    if (!bytecodeFile.existsSync()) {
      stderr.writeln('error: bytecode not found: ${bytecodeFile.path}');
      exitCode = 1;
      return;
    }
    final bytecode = bytecodeFile.readAsBytesSync();
    final manifest = MiniAppManifest(
      schemaVersion: 1,
      appId: 'hello',
      version: specification.version,
      buildId: specification.buildId,
      runtimeId: runtimeId,
      hostApiVersion: int.parse(
        _requiredEnvironment('MINI_APP_HOST_API_VERSION'),
      ),
      entryRoute: '/home',
      modules: <String, MiniAppModuleManifest>{
        'main': MiniAppModuleManifest(
          file: 'modules/main.bytecode',
          sha256: '',
          size: 0,
          libraryPrefix: specification.libraryPrefix,
        ),
      },
      routes: const <String, String>{'/home': 'main', '/detail': 'main'},
      assets: const <String, MiniAppAssetManifest>{
        'message.txt': MiniAppAssetManifest(sha256: '', size: 0),
      },
    );
    final packageBytes = MiniAppPackageBuilder(signer: signer).build(
      manifest: manifest,
      modules: <String, Uint8List>{'main': bytecode},
      assets: <String, Uint8List>{
        'message.txt': Uint8List.fromList(
          utf8.encode(specification.assetMessage),
        ),
      },
    );
    final packageHash = sha256Hex(packageBytes);
    MiniAppPackageVerifier(
      verifier: signer,
      expectedRuntimeId: runtimeId,
    ).verify(packageBytes, expectedPackageSha256: packageHash);

    final packageFileName = 'hello-${specification.version}.fmp';
    File('${packageDirectory.path}/$packageFileName')
        .writeAsBytesSync(packageBytes, flush: true);
    releases[specification.version] = <String, Object?>{
      'version': specification.version,
      'buildId': specification.buildId,
      'runtimeId': runtimeId,
      'packageUrl': '../packages/$packageFileName',
      'packageSha256': packageHash,
      'packageSize': packageBytes.length,
    };
  }

  final versionsDocument = <String, Object?>{
    'schemaVersion': 1,
    'appId': 'hello',
    'initialActiveVersion': _requiredEnvironment('MINI_APP_HELLO_V1_VERSION'),
    'releases': releases,
  };
  File('${releaseDirectory.path}/hello.versions.json')
      .writeAsStringSync(canonicalJsonEncode(versionsDocument), flush: true);
  stdout.writeln('Mini-app repository: ${repository.path}');
}

final class _VersionSpecification {
  const _VersionSpecification({
    required this.version,
    required this.buildId,
    required this.moduleFileName,
    required this.assetMessage,
    required this.libraryPrefix,
  });

  final String version;
  final String buildId;
  final String moduleFileName;
  final String assetMessage;
  final String libraryPrefix;
}

String _requiredEnvironment(String name) {
  final value = Platform.environment[name];
  if (value == null || value.isEmpty) {
    throw StateError('$name is required. Run tool/build_bytecode.sh.');
  }
  return value;
}
