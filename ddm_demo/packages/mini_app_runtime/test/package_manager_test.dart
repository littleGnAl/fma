import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:mini_app_protocol/mini_app_protocol.dart';
import 'package:mini_app_runtime/mini_app_runtime.dart';
import 'package:test/test.dart';

void main() {
  test('an installed package opens offline after manager recreation', () async {
    final fixture = _PackageFixture.create();
    final transport = _MemoryTransport(fixture.packageBytes);
    final store = _MemoryPackageStore();
    final verifier = MiniAppPackageVerifier(
      verifier: DevHmacManifestSigner(fixture.signingKey),
      expectedRuntimeId: fixture.release.runtimeId,
    );

    final firstManager = MiniAppPackageManager(
      transport: transport,
      store: store,
      verifier: verifier,
    );
    final first = await firstManager.prepare(fixture.release);

    transport.online = false;
    final restartedManager = MiniAppPackageManager(
      transport: transport,
      store: store,
      verifier: verifier,
    );
    final offline = await restartedManager.prepare(fixture.release);

    expect(first.manifest.version, '1.0.0');
    expect(offline.manifest.version, '1.0.0');
    expect(offline.moduleBytes('main'), fixture.moduleBytes);
    expect(transport.downloadCount, 1);
  });

  test('concurrent prepares share one download', () async {
    final fixture = _PackageFixture.create();
    final transport = _DelayedTransport(fixture.packageBytes);
    final manager = MiniAppPackageManager(
      transport: transport,
      store: _MemoryPackageStore(),
      verifier: MiniAppPackageVerifier(
        verifier: DevHmacManifestSigner(fixture.signingKey),
        expectedRuntimeId: fixture.release.runtimeId,
      ),
    );

    final first = manager.prepare(fixture.release);
    final second = manager.prepare(fixture.release);
    await Future<void>.delayed(Duration.zero);

    expect(transport.downloadCount, 1);
    transport.complete();
    final results = await Future.wait(<Future<VerifiedMiniAppPackage>>[
      first,
      second,
    ]);
    expect(results.map((package) => package.manifest.version), <String>[
      '1.0.0',
      '1.0.0',
    ]);
  });
}

final class _MemoryTransport implements MiniAppArtifactTransport {
  _MemoryTransport(this.bytes);

  final Uint8List bytes;
  var online = true;
  var downloadCount = 0;

  @override
  Future<Uint8List> download(Uri uri) async {
    downloadCount += 1;
    if (!online) {
      throw StateError('offline');
    }
    return Uint8List.fromList(bytes);
  }
}

final class _MemoryPackageStore implements MiniAppPackageStore {
  final _packages = <String, Uint8List>{};

  @override
  Future<void> installAtomically(String cacheKey, Uint8List bytes) async {
    _packages[cacheKey] = Uint8List.fromList(bytes);
  }

  @override
  Future<Uint8List?> read(String cacheKey) async {
    final bytes = _packages[cacheKey];
    return bytes == null ? null : Uint8List.fromList(bytes);
  }
}

final class _DelayedTransport implements MiniAppArtifactTransport {
  _DelayedTransport(this.bytes);

  final Uint8List bytes;
  final _completion = Completer<void>();
  var downloadCount = 0;

  void complete() => _completion.complete();

  @override
  Future<Uint8List> download(Uri uri) async {
    downloadCount += 1;
    await _completion.future;
    return Uint8List.fromList(bytes);
  }
}

final class _PackageFixture {
  _PackageFixture({
    required this.signingKey,
    required this.moduleBytes,
    required this.packageBytes,
    required this.release,
  });

  factory _PackageFixture.create() {
    final signingKey = utf8.encode('local-ddm-mvp-signing-key');
    final moduleBytes = Uint8List.fromList(<int>[0x44, 0x44, 0x4d, 0x01]);
    const manifest = MiniAppManifest(
      schemaVersion: 1,
      appId: 'hello',
      version: '1.0.0',
      buildId: 'mvp.1',
      runtimeId: 'ios-simulator-debug-ddm-mvp-v1',
      hostApiVersion: 1,
      entryRoute: '/home',
      modules: <String, MiniAppModuleManifest>{
        'main': MiniAppModuleManifest(
          file: 'modules/main.bytecode',
          sha256: '',
          size: 0,
          libraryPrefix: 'miniapp/hello/1.0.0/mvp.1',
        ),
      },
      routes: <String, String>{'/home': 'main', '/detail': 'main'},
      assets: <String, MiniAppAssetManifest>{},
    );
    final packageBytes =
        MiniAppPackageBuilder(signer: DevHmacManifestSigner(signingKey)).build(
          manifest: manifest,
          modules: <String, Uint8List>{'main': moduleBytes},
          assets: <String, Uint8List>{},
        );
    final release = MiniAppRelease(
      appId: 'hello',
      version: '1.0.0',
      buildId: 'mvp.1',
      runtimeId: 'ios-simulator-debug-ddm-mvp-v1',
      packageUri: Uri.parse('http://127.0.0.1:8088/packages/hello-1.fmp'),
      packageSha256: sha256Hex(packageBytes),
      packageSize: packageBytes.length,
    );
    return _PackageFixture(
      signingKey: signingKey,
      moduleBytes: moduleBytes,
      packageBytes: packageBytes,
      release: release,
    );
  }

  final List<int> signingKey;
  final Uint8List moduleBytes;
  final Uint8List packageBytes;
  final MiniAppRelease release;
}
