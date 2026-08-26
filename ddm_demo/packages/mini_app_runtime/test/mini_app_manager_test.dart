import 'dart:convert';
import 'dart:typed_data';

import 'package:mini_app_protocol/mini_app_protocol.dart';
import 'package:mini_app_runtime/mini_app_runtime.dart';
import 'package:mini_app_sdk/mini_app_sdk.dart';
import 'package:test/test.dart';

void main() {
  test(
    'sessions lock versions and rollback reuses the loaded definition',
    () async {
      final fixture = _RuntimeFixture.create();
      final catalog = _MutableCatalog(fixture.v1.release);
      final transport = _MapTransport(<Uri, Uint8List>{
        fixture.v1.release.packageUri: fixture.v1.packageBytes,
        fixture.v2.release.packageUri: fixture.v2.packageBytes,
      });
      final ddmRuntime = _FakeDdmRuntime();
      final manager = MiniAppManager(
        runtimeId: fixture.runtimeId,
        catalog: catalog,
        packageManager: MiniAppPackageManager(
          transport: transport,
          store: _MemoryPackageStore(),
          verifier: MiniAppPackageVerifier(
            verifier: DevHmacManifestSigner(fixture.signingKey),
            expectedRuntimeId: fixture.runtimeId,
          ),
        ),
        ddmRuntime: ddmRuntime,
      );
      final navigator = _RecordingNavigator();

      final firstOpen = await manager.open(
        MiniAppLocation.parse('miniapp://hello/home?source=test'),
        navigator: navigator,
      );
      expect(firstOpen.page, 'v1:/home:test');

      catalog.activeRelease = fixture.v2.release;
      final secondOpen = await manager.open(
        MiniAppLocation.parse('miniapp://hello/home'),
        navigator: navigator,
      );

      expect(firstOpen.session.buildPage('/detail'), 'v1:/detail:');
      expect(secondOpen.page, 'v2:/home:');

      catalog.activeRelease = fixture.v1.release;
      final rolledBack = await manager.open(
        MiniAppLocation.parse('miniapp://hello/home'),
        navigator: navigator,
      );

      expect(rolledBack.page, 'v1:/home:');
      expect(ddmRuntime.loadCountFor(1), 1);
      expect(ddmRuntime.loadCountFor(2), 1);
    },
  );

  test(
    'a loaded definition survives package cache deletion in the same process',
    () async {
      final fixture = _RuntimeFixture.create();
      final transport = _MapTransport(<Uri, Uint8List>{
        fixture.v1.release.packageUri: fixture.v1.packageBytes,
      });
      final store = _MemoryPackageStore();
      final ddmRuntime = _FakeDdmRuntime();
      final manager = MiniAppManager(
        runtimeId: fixture.runtimeId,
        catalog: _MutableCatalog(fixture.v1.release),
        packageManager: MiniAppPackageManager(
          transport: transport,
          store: store,
          verifier: MiniAppPackageVerifier(
            verifier: DevHmacManifestSigner(fixture.signingKey),
            expectedRuntimeId: fixture.runtimeId,
          ),
        ),
        ddmRuntime: ddmRuntime,
      );

      await manager.open(
        MiniAppLocation.parse('miniapp://hello/home'),
        navigator: _RecordingNavigator(),
      );
      store.packages.clear();
      transport.packages.clear();

      final reopened = await manager.open(
        MiniAppLocation.parse('miniapp://hello/detail'),
        navigator: _RecordingNavigator(),
      );

      expect(reopened.page, 'v1:/detail:');
      expect(ddmRuntime.loadCountFor(1), 1);
    },
  );

  test('a candidate is promoted only after package load succeeds', () async {
    final fixture = _RuntimeFixture.create();
    final catalog = _MutableCatalog(fixture.v1.release);
    final manager = MiniAppManager(
      runtimeId: fixture.runtimeId,
      catalog: catalog,
      packageManager: MiniAppPackageManager(
        transport: _MapTransport(<Uri, Uint8List>{
          fixture.v1.release.packageUri: fixture.v1.packageBytes,
        }),
        store: _MemoryPackageStore(),
        verifier: MiniAppPackageVerifier(
          verifier: DevHmacManifestSigner(fixture.signingKey),
          expectedRuntimeId: fixture.runtimeId,
        ),
      ),
      ddmRuntime: _FakeDdmRuntime(),
    );

    await manager.open(
      MiniAppLocation.parse('miniapp://hello/home'),
      navigator: _RecordingNavigator(),
    );
    catalog.activeRelease = fixture.v2.release;
    await expectLater(
      manager.open(
        MiniAppLocation.parse('miniapp://hello/home'),
        navigator: _RecordingNavigator(),
      ),
      throwsStateError,
    );

    expect(catalog.promoted, <MiniAppRelease>[fixture.v1.release]);
  });

  test('a DDM failure before VM entry can be retried', () async {
    final fixture = _RuntimeFixture.create();
    final ddmRuntime = _RetryableDdmRuntime();
    final manager = MiniAppManager(
      runtimeId: fixture.runtimeId,
      catalog: _MutableCatalog(fixture.v1.release),
      packageManager: MiniAppPackageManager(
        transport: _MapTransport(<Uri, Uint8List>{
          fixture.v1.release.packageUri: fixture.v1.packageBytes,
        }),
        store: _MemoryPackageStore(),
        verifier: MiniAppPackageVerifier(
          verifier: DevHmacManifestSigner(fixture.signingKey),
          expectedRuntimeId: fixture.runtimeId,
        ),
      ),
      ddmRuntime: ddmRuntime,
    );

    Future<MiniAppOpenResult> open() => manager.open(
      MiniAppLocation.parse('miniapp://hello/home'),
      navigator: _RecordingNavigator(),
    );

    await expectLater(open(), throwsA(isA<MiniAppDdmLoadException>()));
    expect((await open()).page, 'retried:/home');
    expect(ddmRuntime.loadCount, 2);
  });

  test('an incomplete registration is rejected and not loaded again', () async {
    final fixture = _RuntimeFixture.create();
    final ddmRuntime = _IncompleteDdmRuntime();
    final manager = MiniAppManager(
      runtimeId: fixture.runtimeId,
      catalog: _MutableCatalog(fixture.v1.release),
      packageManager: MiniAppPackageManager(
        transport: _MapTransport(<Uri, Uint8List>{
          fixture.v1.release.packageUri: fixture.v1.packageBytes,
        }),
        store: _MemoryPackageStore(),
        verifier: MiniAppPackageVerifier(
          verifier: DevHmacManifestSigner(fixture.signingKey),
          expectedRuntimeId: fixture.runtimeId,
        ),
      ),
      ddmRuntime: ddmRuntime,
    );

    Future<MiniAppOpenResult> open() => manager.open(
      MiniAppLocation.parse('miniapp://hello/home'),
      navigator: _RecordingNavigator(),
    );

    await expectLater(open(), throwsStateError);
    await expectLater(open(), throwsStateError);
    expect(ddmRuntime.loadCount, 1);
  });
}

final class _MutableCatalog implements MiniAppReleaseCatalog {
  _MutableCatalog(this.activeRelease);

  MiniAppRelease activeRelease;
  final promoted = <MiniAppRelease>[];

  @override
  Future<void> promote(MiniAppRelease release) async {
    promoted.add(release);
  }

  @override
  Future<MiniAppRelease> resolve(String appId, String runtimeId) async {
    if (activeRelease.appId != appId || activeRelease.runtimeId != runtimeId) {
      throw StateError('release not found');
    }
    return activeRelease;
  }
}

final class _MapTransport implements MiniAppArtifactTransport {
  _MapTransport(this.packages);

  final Map<Uri, Uint8List> packages;

  @override
  Future<Uint8List> download(Uri uri) async {
    final bytes = packages[uri];
    if (bytes == null) {
      throw StateError('package not found: $uri');
    }
    return Uint8List.fromList(bytes);
  }
}

final class _MemoryPackageStore implements MiniAppPackageStore {
  final packages = <String, Uint8List>{};

  @override
  Future<void> installAtomically(String cacheKey, Uint8List bytes) async {
    packages[cacheKey] = Uint8List.fromList(bytes);
  }

  @override
  Future<Uint8List?> read(String cacheKey) async {
    final bytes = packages[cacheKey];
    return bytes == null ? null : Uint8List.fromList(bytes);
  }
}

final class _FakeDdmRuntime implements MiniAppDdmRuntime {
  final _loadCounts = <int, int>{};

  int loadCountFor(int marker) => _loadCounts[marker] ?? 0;

  @override
  Future<Object?> load(Uint8List bytecode) async {
    final marker = bytecode.single;
    _loadCounts[marker] = loadCountFor(marker) + 1;
    final versionLabel = marker == 1 ? 'v1' : 'v2';
    return (MiniAppRegistrar registrar) {
      for (final path in <String>['/home', '/detail']) {
        registrar.registerPage(path, (context) {
          return '$versionLabel:$path:${context.query['source'] ?? ''}';
        });
      }
    };
  }
}

final class _IncompleteDdmRuntime implements MiniAppDdmRuntime {
  var loadCount = 0;

  @override
  Future<Object?> load(Uint8List bytecode) async {
    loadCount += 1;
    return (MiniAppRegistrar registrar) {
      registrar.registerPage('/home', (context) => 'incomplete');
    };
  }
}

final class _RetryableDdmRuntime implements MiniAppDdmRuntime {
  var loadCount = 0;

  @override
  Future<Object?> load(Uint8List bytecode) async {
    loadCount += 1;
    if (loadCount == 1) {
      throw const MiniAppDdmLoadException(
        state: MiniAppDdmLoadState.notEnteredVm,
        message: 'Synthetic pre-VM failure.',
      );
    }
    return (MiniAppRegistrar registrar) {
      for (final path in <String>['/home', '/detail']) {
        registrar.registerPage(path, (context) => 'retried:$path');
      }
    };
  }
}

final class _RecordingNavigator implements MiniAppNavigator {
  @override
  void pop() {}

  @override
  Future<void> push(
    String path, {
    Map<String, String> query = const <String, String>{},
  }) async {}
}

final class _RuntimeFixture {
  _RuntimeFixture({
    required this.runtimeId,
    required this.signingKey,
    required this.v1,
    required this.v2,
  });

  factory _RuntimeFixture.create() {
    const runtimeId = 'ios-simulator-debug-ddm-mvp-v1';
    final signingKey = utf8.encode('local-ddm-mvp-signing-key');
    return _RuntimeFixture(
      runtimeId: runtimeId,
      signingKey: signingKey,
      v1: _VersionFixture.create(
        runtimeId: runtimeId,
        signingKey: signingKey,
        version: '1.0.0',
        buildId: 'mvp.1',
        marker: 1,
      ),
      v2: _VersionFixture.create(
        runtimeId: runtimeId,
        signingKey: signingKey,
        version: '2.0.0',
        buildId: 'mvp.2',
        marker: 2,
      ),
    );
  }

  final String runtimeId;
  final List<int> signingKey;
  final _VersionFixture v1;
  final _VersionFixture v2;
}

final class _VersionFixture {
  _VersionFixture({required this.release, required this.packageBytes});

  factory _VersionFixture.create({
    required String runtimeId,
    required List<int> signingKey,
    required String version,
    required String buildId,
    required int marker,
  }) {
    final moduleBytes = Uint8List.fromList(<int>[marker]);
    final packageBytes =
        MiniAppPackageBuilder(signer: DevHmacManifestSigner(signingKey)).build(
          manifest: MiniAppManifest(
            schemaVersion: 1,
            appId: 'hello',
            version: version,
            buildId: buildId,
            runtimeId: runtimeId,
            hostApiVersion: 1,
            entryRoute: '/home',
            modules: <String, MiniAppModuleManifest>{
              'main': MiniAppModuleManifest(
                file: 'modules/main.bytecode',
                sha256: '',
                size: 0,
                libraryPrefix: 'miniapp/hello/$version/$buildId',
              ),
            },
            routes: const <String, String>{'/home': 'main', '/detail': 'main'},
            assets: const <String, MiniAppAssetManifest>{},
          ),
          modules: <String, Uint8List>{'main': moduleBytes},
          assets: <String, Uint8List>{},
        );
    return _VersionFixture(
      packageBytes: packageBytes,
      release: MiniAppRelease(
        appId: 'hello',
        version: version,
        buildId: buildId,
        runtimeId: runtimeId,
        packageUri: Uri.parse('http://127.0.0.1:8088/$version.fmp'),
        packageSha256: sha256Hex(packageBytes),
        packageSize: packageBytes.length,
      ),
    );
  }

  final MiniAppRelease release;
  final Uint8List packageBytes;
}
