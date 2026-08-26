import 'dart:io';

import 'package:mini_app_runtime/mini_app_runtime.dart';
import 'package:test/test.dart';

void main() {
  test('a cached release survives store recreation', () async {
    final root = await Directory.systemTemp.createTemp('release_store_test.');
    addTearDown(() => root.delete(recursive: true));
    final release = MiniAppRelease(
      appId: 'hello',
      version: '2.0.0',
      buildId: 'mvp.2',
      runtimeId: 'ios-simulator-debug-ddm-mvp-v1',
      packageUri: Uri.parse('http://127.0.0.1:8088/hello-2.0.0.fmp'),
      packageSha256: 'sha-2',
      packageSize: 84,
    );

    final store = FileMiniAppReleaseStore(root);
    await store.write(release);
    final restored = await FileMiniAppReleaseStore(root)
        .read(release.appId, release.runtimeId);
    final restoredVersion = await store.readVersion(release.cacheKey);

    expect(restored?.version, '2.0.0');
    expect(restored?.packageUri, release.packageUri);
    expect(restored?.packageSha256, 'sha-2');
    expect(restored?.packageSize, 84);
    expect(restoredVersion?.cacheKey, release.cacheKey);
  });

  test(
    'promoting a new release preserves versioned release metadata',
    () async {
      final root = await Directory.systemTemp.createTemp('release_store_test.');
      addTearDown(() => root.delete(recursive: true));
      final v1 = _release('1.0.0', 'mvp.1');
      final v2 = _release('2.0.0', 'mvp.2');
      final store = FileMiniAppReleaseStore(root);

      await store.write(v1);
      await store.write(v2);

      expect((await store.read('hello', v1.runtimeId))?.version, '2.0.0');
      expect((await store.readVersion(v1.cacheKey))?.version, '1.0.0');
      expect((await store.readVersion(v2.cacheKey))?.version, '2.0.0');
    },
  );
}

MiniAppRelease _release(String version, String buildId) => MiniAppRelease(
  appId: 'hello',
  version: version,
  buildId: buildId,
  runtimeId: 'ios-simulator-debug-ddm-mvp-v1',
  packageUri: Uri.parse('http://127.0.0.1:8088/hello-$version.fmp'),
  packageSha256: 'sha-$version',
  packageSize: 84,
);
