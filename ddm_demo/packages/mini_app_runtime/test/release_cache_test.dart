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

    final online = await CachingMiniAppReleaseCatalog(
      remote: remote,
      store: store,
    ).resolve(release.appId, release.runtimeId);
    remote.online = false;
    final offline = await CachingMiniAppReleaseCatalog(
      remote: remote,
      store: store,
    ).resolve(release.appId, release.runtimeId);

    expect(online.version, '1.0.0');
    expect(offline.version, '1.0.0');
    expect(offline.packageUri, release.packageUri);
    expect(remote.resolveCount, 2);
  });
}

final class _ToggleCatalog implements MiniAppReleaseCatalog {
  _ToggleCatalog(this.release);

  final MiniAppRelease release;
  var online = true;
  var resolveCount = 0;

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
  Future<void> write(MiniAppRelease release) async {
    releases['${release.runtimeId}/${release.appId}'] = release;
  }
}
