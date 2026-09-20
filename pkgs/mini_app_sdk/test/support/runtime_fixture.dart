import 'dart:typed_data';

import 'package:mini_app_protocol/mini_app_protocol.dart';
import 'package:mini_app_sdk/mini_app_host.dart';

class PackageFixture {
  PackageFixture({
    String appId = 'hello',
    String version = '1.0.0',
    int bytecodeId = 1,
  }) {
    final bytes = MiniAppPackageBuilder(signer: signer).build(
      manifest: MiniAppManifest(
        schemaVersion: 2,
        appId: appId,
        version: version,
        buildId: 'test-$version',
        runtimeId: 'test-runtime',
        hostApiVersion: 2,
        modules: {
          'main': MiniAppModuleManifest(
            file: 'modules/main.bytecode',
            sha256: '',
            size: 0,
            libraryPrefix: 'test/$appId/$version',
          ),
        },
        assets: {'message.txt': MiniAppAssetManifest(sha256: '', size: 0)},
      ),
      modules: {
        'main': Uint8List.fromList([bytecodeId]),
      },
      assets: {
        'message.txt': Uint8List.fromList([65]),
      },
    );
    release = MiniAppRelease(
      appId: appId,
      version: version,
      buildId: 'test-$version',
      runtimeId: 'test-runtime',
      packageUri: Uri.parse('https://example.test/$appId-$version.fmp'),
      packageSha256: sha256Hex(bytes),
      packageSize: bytes.length,
    );
    transport = MemoryTransport({release.packageUri: bytes});
    catalog = TestCatalog(release);
  }

  final signer = DevHmacManifestSigner(Uint8List.fromList([1, 2, 3]));
  late final MiniAppRelease release;
  late final MemoryTransport transport;
  late final TestCatalog catalog;
  final store = MemoryPackageStore();

  void add(PackageFixture fixture) {
    transport.packages.addAll(fixture.transport.packages);
    catalog.releases[fixture.release.appId] = fixture.release;
  }

  MiniAppManager manager(
    MiniAppDdmRuntime loader, {
    Duration idleTimeout = const Duration(minutes: 5),
    MiniAppReleaseCatalog? catalog,
  }) => MiniAppManager(
    runtimeId: 'test-runtime',
    catalog: catalog ?? this.catalog,
    packageManager: MiniAppPackageManager(
      transport: transport,
      store: store,
      verifier: MiniAppPackageVerifier(
        verifier: signer,
        expectedRuntimeId: 'test-runtime',
      ),
    ),
    ddmRuntime: loader,
    idleTimeout: idleTimeout,
  );
}

class TestCatalog implements MiniAppReleaseCatalog {
  TestCatalog(MiniAppRelease release) : releases = {release.appId: release};
  final Map<String, MiniAppRelease> releases;
  final promoted = <MiniAppRelease>[];

  @override
  Future<MiniAppRelease> resolve(String appId, String runtimeId) async =>
      releases[appId]!;

  @override
  Future<void> promote(MiniAppRelease release) async {
    promoted.add(release);
  }
}

class MemoryTransport implements MiniAppArtifactTransport {
  MemoryTransport(this.packages);

  final Map<Uri, Uint8List> packages;
  Future<void> Function()? beforeDownload;
  int downloads = 0;

  @override
  Future<Uint8List> download(Uri uri) async {
    downloads++;
    await beforeDownload?.call();
    return packages[uri]!;
  }
}

class MemoryPackageStore implements MiniAppPackageStore {
  final _packages = <String, Uint8List>{};

  void clear() => _packages.clear();

  @override
  Future<Uint8List?> read(String cacheKey) async => _packages[cacheKey];

  @override
  Future<void> installAtomically(String cacheKey, Uint8List bytes) async {
    _packages[cacheKey] = bytes;
  }
}

class MemoryReleaseStore implements MiniAppReleaseStore {
  MiniAppRelease? current;
  final versions = <String, MiniAppRelease>{};
  @override
  Future<MiniAppRelease?> read(String appId, String runtimeId) async => current;
  @override
  Future<MiniAppRelease?> readVersion(String cacheKey) async =>
      versions[cacheKey];
  @override
  Future<void> write(MiniAppRelease release) async {
    current = release;
    versions[release.cacheKey] = release;
  }
}

class TestDdmRuntime implements MiniAppDdmRuntime {
  int loads = 0;
  Object? entrypoint;
  final entrypoints = <int, Object?>{};
  Future<void> Function()? beforeLoad;

  @override
  Future<Object?> load(Uint8List bytecode) async {
    loads++;
    await beforeLoad?.call();
    return entrypoints[bytecode.first] ?? entrypoint;
  }
}
