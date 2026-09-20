import 'dart:io';

import 'package:mini_app_runtime/mini_app_runtime.dart';
import 'package:test/test.dart';

void main() {
  test('the last resolved release remains available offline', () async {
    final release = MiniAppRelease(
      appId: 'hello',
      version: '1.0.0',
      buildId: 'mvp.1',
      runtimeId: 'ios-simulator-debug-ddm-mvp-v1',
      packageUri: Uri.parse('http://127.0.0.1:8088/hello-1.0.0.fmp'),
      packageSha256: 'package-sha',
      packageSize: 42,
    );
    final remote = _ToggleCatalog(release);
    final store = _MemoryReleaseStore();
    final catalog = CachingMiniAppReleaseCatalog(remote: remote, store: store);

    final online = await catalog.resolve(release.appId, release.runtimeId);
    await catalog.promote(online);
    remote.online = false;
    final offline = await catalog.resolve(release.appId, release.runtimeId);

    expect(online.version, '1.0.0');
    expect(offline.version, '1.0.0');
    expect(offline.packageUri, release.packageUri);
    expect(remote.resolveCount, 2);
  });

  test(
    'an uninstalled candidate does not replace the stable release',
    () async {
      final v1 = _release('1.0.0', 'mvp.1');
      final v2 = _release('2.0.0', 'mvp.2');
      final remote = _ToggleCatalog(v1);
      final catalog = CachingMiniAppReleaseCatalog(
        remote: remote,
        store: _MemoryReleaseStore(),
      );

      final installed = await catalog.resolve(v1.appId, v1.runtimeId);
      await catalog.promote(installed);
      remote.release = v2;
      expect((await catalog.resolve(v1.appId, v1.runtimeId)).version, '2.0.0');

      remote.online = false;
      final offline = await catalog.resolve(v1.appId, v1.runtimeId);

      expect(offline.version, '1.0.0');
    },
  );
}

MiniAppRelease _release(String version, String buildId) => MiniAppRelease(
  appId: 'hello',
  version: version,
  buildId: buildId,
  runtimeId: 'ios-simulator-debug-ddm-mvp-v1',
  packageUri: Uri.parse('http://127.0.0.1:8088/hello-$version.fmp'),
  packageSha256: 'package-sha-$version',
  packageSize: 42,
);

final class _ToggleCatalog implements MiniAppReleaseCatalog {
  _ToggleCatalog(this.release);

  MiniAppRelease release;
  var online = true;
  var resolveCount = 0;

  @override
  Future<void> promote(MiniAppRelease release) async {}

  @override
  Future<MiniAppRelease> resolve(String appId, String runtimeId) async {
    resolveCount += 1;
    if (!online) {
      throw const SocketException('offline');
    }
    return release;
  }
}

final class _MemoryReleaseStore implements MiniAppReleaseStore {
  final releases = <String, MiniAppRelease>{};

  @override
  Future<MiniAppRelease?> read(String appId, String runtimeId) async {
    return releases['$runtimeId/$appId'];
  }

  @override
  Future<MiniAppRelease?> readVersion(String cacheKey) async {
    return releases[cacheKey];
  }

  @override
  Future<void> write(MiniAppRelease release) async {
    releases['${release.runtimeId}/${release.appId}'] = release;
    releases[release.cacheKey] = release;
  }
}
