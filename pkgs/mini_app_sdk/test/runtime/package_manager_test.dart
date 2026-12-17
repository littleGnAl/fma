import 'dart:async';

import 'package:mini_app_protocol/mini_app_protocol.dart';
import 'package:mini_app_sdk/mini_app_host.dart';
import 'package:test/test.dart';

import '../support/runtime_fixture.dart';

void main() {
  late PackageFixture fixture;

  setUp(() => fixture = PackageFixture());

  MiniAppPackageManager createManager() => MiniAppPackageManager(
    transport: fixture.transport,
    store: fixture.store,
    verifier: MiniAppPackageVerifier(
      verifier: fixture.signer,
      expectedRuntimeId: fixture.release.runtimeId,
    ),
  );

  test('an installed package opens offline after manager recreation', () async {
    final first = await createManager().prepare(fixture.release);
    fixture.transport.packages.clear();
    final offline = await createManager().prepare(fixture.release);

    expect(first.manifest.version, '1.0.0');
    expect(offline.manifest.version, '1.0.0');
    expect(offline.moduleBytes('main'), [1]);
    expect(fixture.transport.downloads, 1);
  });

  test('cache hits and concurrent prepares check each declared size', () async {
    final manager = createManager();
    final release = fixture.release;
    final wrongSize = MiniAppRelease(
      appId: release.appId,
      version: release.version,
      buildId: release.buildId,
      runtimeId: release.runtimeId,
      packageUri: release.packageUri,
      packageSha256: release.packageSha256,
      packageSize: release.packageSize + 1,
    );
    final failure = throwsA(
      isA<MiniAppPackageException>().having(
        (error) => error.code,
        'code',
        MiniAppPackageError.integrityFailed,
      ),
    );
    await manager.prepare(release);
    await expectLater(manager.prepare(wrongSize), failure);
    final valid = manager.prepare(release);
    await expectLater(manager.prepare(wrongSize), failure);
    expect((await valid).manifest.version, release.version);
    expect(fixture.transport.downloads, 1);
  });

  test('concurrent prepares share one download', () async {
    final manager = createManager();
    final download = Completer<void>();
    fixture.transport.beforeDownload = () => download.future;
    final first = manager.prepare(fixture.release);
    final second = manager.prepare(fixture.release);
    await Future<void>.delayed(Duration.zero);

    expect(fixture.transport.downloads, 1);
    download.complete();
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
