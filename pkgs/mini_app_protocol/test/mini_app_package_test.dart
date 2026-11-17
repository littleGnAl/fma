import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:mini_app_protocol/mini_app_protocol.dart';
import 'package:test/test.dart';

void main() {
  const manifest = MiniAppManifest(
    schemaVersion: 2,
    appId: 'hello',
    version: '1.0.0',
    buildId: 'mvp.1',
    runtimeId: 'ios-simulator-debug-ddm-mvp-v1',
    hostApiVersion: miniAppHostApiVersion,
    modules: <String, MiniAppModuleManifest>{
      'main': MiniAppModuleManifest(
        file: 'modules/main.bytecode',
        sha256: '',
        size: 0,
        libraryPrefix: 'miniapp/hello/1.0.0/mvp.1',
      ),
    },
    assets: <String, MiniAppAssetManifest>{
      'message.txt': MiniAppAssetManifest(sha256: '', size: 0),
    },
  );

  final signingKey = utf8.encode('local-ddm-mvp-signing-key');

  Uint8List buildPackage() =>
      MiniAppPackageBuilder(signer: DevHmacManifestSigner(signingKey)).build(
        manifest: manifest,
        modules: <String, Uint8List>{
          'main': Uint8List.fromList(<int>[0x44, 0x44, 0x4d, 0x01]),
        },
        assets: <String, Uint8List>{
          'message.txt': Uint8List.fromList(utf8.encode('hello asset')),
        },
      );

  MiniAppPackageVerifier verifier() => MiniAppPackageVerifier(
    verifier: DevHmacManifestSigner(signingKey),
    expectedRuntimeId: 'ios-simulator-debug-ddm-mvp-v1',
  );

  test('an authentic package is verified and exposes its payloads', () {
    final packageBytes = buildPackage();

    final verified = verifier().verify(
      packageBytes,
      expectedPackageSha256: sha256Hex(packageBytes),
    );

    expect(verified.manifest.appId, 'hello');
    expect(verified.manifest.toJson(), isNot(contains('routes')));
    expect(verified.manifest.toJson(), isNot(contains('entryRoute')));
    expect(verified.moduleBytes('main'), <int>[0x44, 0x44, 0x4d, 0x01]);
    expect(utf8.decode(verified.assetBytes('message.txt')), 'hello asset');
  });

  test('an unsupported host API is still rejected by the package protocol', () {
    final bytes = buildPackage();
    final supported = verifier()
        .verify(bytes, expectedPackageSha256: sha256Hex(bytes))
        .manifest;
    final incompatible = MiniAppManifest.fromJson({
      ...supported.toJson(),
      'hostApiVersion': miniAppHostApiVersion + 1,
    });
    expect(
      () =>
          MiniAppPackageBuilder(signer: DevHmacManifestSigner(signingKey))
              .build(
                manifest: incompatible,
                modules: {
                  'main': Uint8List.fromList([1]),
                },
                assets: {
                  'message.txt': Uint8List.fromList([2]),
                },
              ),
      throwsFormatException,
    );
  });

  test('a changed manifest is rejected even with updated archive metadata', () {
    final packageBytes = buildPackage();
    final archive = ZipDecoder().decodeBytes(packageBytes);
    final manifestFile = archive.find('manifest.json')!;
    final changedManifest = utf8
        .decode(manifestFile.readBytes()!)
        .replaceFirst('"version":"1.0.0"', '"version":"9.0.0"');
    archive.add(ArchiveFile.string('manifest.json', changedManifest));
    final changedPackage = ZipEncoder().encodeBytes(
      archive,
      modified: DateTime.utc(2020),
    );

    expect(
      () => verifier().verify(
        changedPackage,
        expectedPackageSha256: sha256Hex(changedPackage),
      ),
      throwsA(
        isA<MiniAppPackageException>().having(
          (error) => error.code,
          'code',
          MiniAppPackageError.integrityFailed,
        ),
      ),
    );
  });

  test('a changed module is rejected even with updated archive metadata', () {
    final archive = ZipDecoder().decodeBytes(buildPackage())
      ..add(
        ArchiveFile.bytes(
          'modules/main.bytecode',
          Uint8List.fromList(<int>[0x00]),
        ),
      );
    final changedPackage = ZipEncoder().encodeBytes(
      archive,
      modified: DateTime.utc(2020),
    );

    expect(
      () => verifier().verify(
        changedPackage,
        expectedPackageSha256: sha256Hex(changedPackage),
      ),
      throwsA(
        isA<MiniAppPackageException>().having(
          (error) => error.code,
          'code',
          MiniAppPackageError.integrityFailed,
        ),
      ),
    );
  });
}
