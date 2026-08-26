import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mini_app_protocol/mini_app_protocol.dart';

const _defaultRuntimeId = 'ios-simulator-debug-ddm-mvp-v1';
const _defaultSigningKey = 'local-ddm-mvp-signing-key';

void main() {
  final demoRoot = File.fromUri(Platform.script).parent.parent;
  final moduleRoot = Directory('${demoRoot.path}/build/mini_app_modules');
  final repository = Directory('${demoRoot.path}/build/mini_app_repository');
  final packageDirectory = Directory('${repository.path}/packages')
    ..createSync(recursive: true);
  final releaseDirectory = Directory('${repository.path}/releases')
    ..createSync(recursive: true);
  final runtimeId =
      Platform.environment['MINI_APP_RUNTIME_ID'] ?? _defaultRuntimeId;
  final signingKey = utf8.encode(
    Platform.environment['MINI_APP_DEV_SIGNING_KEY'] ?? _defaultSigningKey,
  );
  final signer = DevHmacManifestSigner(signingKey);

  final releases = <String, Object?>{};
  for (final specification in const <_VersionSpecification>[
    _VersionSpecification(
      version: '1.0.0',
      buildId: 'mvp.1',
      moduleFileName: 'hello_v1.bytecode',
      assetMessage: 'Packaged asset from hello v1',
    ),
    _VersionSpecification(
      version: '2.0.0',
      buildId: 'mvp.2',
      moduleFileName: 'hello_v2.bytecode',
      assetMessage: 'Packaged asset from hello v2',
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
      hostApiVersion: 1,
      entryRoute: '/home',
      modules: <String, MiniAppModuleManifest>{
        'main': MiniAppModuleManifest(
          file: 'modules/main.bytecode',
          sha256: '',
          size: 0,
          libraryPrefix:
              'miniapp/hello/${specification.version}/'
              '${specification.buildId}',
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
      signer: signer,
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
    'initialActiveVersion': '1.0.0',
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
  });

  final String version;
  final String buildId;
  final String moduleFileName;
  final String assetMessage;
}
