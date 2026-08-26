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

    await FileMiniAppReleaseStore(root).write(release);
    final restored = await FileMiniAppReleaseStore(root)
        .read(release.appId, release.runtimeId);

    expect(restored?.version, '2.0.0');
    expect(restored?.packageUri, release.packageUri);
    expect(restored?.packageSha256, 'sha-2');
    expect(restored?.packageSize, 84);
  });
}
