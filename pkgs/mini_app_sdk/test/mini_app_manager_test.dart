import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_app_sdk/mini_app_host.dart';
import 'package:mini_app_sdk/mini_app_sdk.dart';

import 'support/runtime_fixture.dart';
import 'support/test_app.dart';
import 'support/test_host.dart';

void main() {
  test(
    'catalog failures use SDK release and compatibility error codes',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final fixture = PackageFixture();
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      var missing = true;
      server.listen((request) async {
        if (missing) {
          request.response.statusCode = HttpStatus.notFound;
        } else {
          request.response.write(
            jsonEncode({
              'schemaVersion': 1,
              'appId': 'hello',
              'active': {
                'version': '1.0.0',
                'buildId': 'build',
                'runtimeId': 'incompatible-runtime',
                'packageUrl': '/hello.fma',
                'packageSha256': fixture.release.packageSha256,
                'packageSize': fixture.release.packageSize,
              },
            }),
          );
        }
        await request.response.close();
      });
      final manager = fixture.manager(
        TestDdmRuntime(),
        catalog: HttpMiniAppReleaseCatalog(
          Uri.parse('http://127.0.0.1:${server.port}/'),
        ),
      );
      try {
        await expectLater(
          manager.prefetch('hello'),
          throwsA(
            isA<MiniAppException>().having(
              (e) => e.code,
              'code',
              MiniAppErrorCode.releaseNotFound,
            ),
          ),
        );
        missing = false;
        await expectLater(
          manager.prefetch('hello'),
          throwsA(
            isA<MiniAppException>().having(
              (e) => e.code,
              'code',
              MiniAppErrorCode.incompatibleRuntime,
            ),
          ),
        );
      } finally {
        await manager.close();
        await server.close(force: true);
      }
    }, _NetworkHttpOverrides()),
  );

  test('manager close waits for its in-flight prefetch', () async {
    final fixture = PackageFixture();
    final download = Completer<void>();
    fixture.transport.beforeDownload = () => download.future;
    final manager = fixture.manager(TestDdmRuntime());
    final prefetch = manager.prefetch('hello');
    var closed = false;
    final closing = manager.close().then((_) {
      closed = true;
    });
    await Future<void>.delayed(Duration.zero);
    expect(closed, isFalse);
    download.complete();
    await prefetch;
    await closing;
    expect(closed, isTrue);
  });

  testWidgets('callback failures do not prevent close and scope invalidation', (
    tester,
  ) async {
    final fixture = PackageFixture();
    late FailingCleanupApp app;
    final loader = TestDdmRuntime()
      ..entrypoint = (MiniAppScope scope) => app = FailingCleanupApp(scope);
    final manager = fixture.manager(loader, idleTimeout: Duration.zero);
    final navigator = await pumpHost(tester, manager);
    final result = navigator.push('/home', appId: 'hello');
    await tester.pumpAndSettle();
    final reported = <FlutterErrorDetails>[];
    final previousHandler = FlutterError.onError;
    FlutterError.onError = reported.add;
    try {
      navigator.pop();
      await tester.pumpAndSettle();
      await result;
      await closeHost(tester, manager);
    } finally {
      FlutterError.onError = previousHandler;
    }
    expect(app.closes, 1);
    expect(reported, isNotEmpty);
    expect(
      () => app.scope.assets.bytes('message.txt'),
      throwsA(
        isA<MiniAppException>().having(
          (e) => e.code,
          'code',
          MiniAppErrorCode.scopeClosed,
        ),
      ),
    );
  });

  testWidgets(
    'an invalid candidate automatically falls back to the last healthy release',
    (tester) async {
      final fixture = PackageFixture();
      final bad = PackageFixture(version: '2.0.0', bytecodeId: 2);
      fixture.transport.packages.addAll(bad.transport.packages);
      final store = MemoryReleaseStore();
      final loader = TestDdmRuntime()
        ..entrypoint = (MiniAppScope scope) => TestApp(scope);
      loader.entrypoints[2] = Object();
      final manager = fixture.manager(
        loader,
        idleTimeout: Duration.zero,
        catalog: CachingMiniAppReleaseCatalog(
          remote: fixture.catalog,
          store: store,
        ),
      );
      final navigator = await pumpHost(tester, manager);
      final first = navigator.push('/home', appId: 'hello');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Return result'));
      await tester.pumpAndSettle();
      await first;
      fixture.catalog.releases['hello'] = bad.release;
      Object? failure;
      final fallback = navigator.push('/home', appId: 'hello').catchError((
        Object error,
      ) {
        failure = error;
        return null;
      });
      await tester.pumpAndSettle();
      expect(failure, isNull);
      expect(find.text('hello:1.0.0:null'), findsOneWidget);
      expect(store.current?.version, '1.0.0');
      await tester.tap(find.text('Return result'));
      await tester.pumpAndSettle();
      await fallback;
      expect(loader.loads, 2);
      await closeHost(tester, manager);
    },
  );

  testWidgets('a live App stays usable after external package cache removal', (
    tester,
  ) async {
    final fixture = PackageFixture();
    final loader = TestDdmRuntime()
      ..entrypoint = (MiniAppScope scope) => TestApp(scope);
    final manager = fixture.manager(loader);
    final navigator = await pumpHost(tester, manager);
    final first = navigator.push('/home', appId: 'hello');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Return result'));
    await tester.pumpAndSettle();
    await first;
    fixture.store.clear();
    fixture.transport.packages.clear();
    final second = navigator.push('/home', appId: 'hello');
    await tester.pumpAndSettle();
    expect(find.text('hello:1.0.0:null'), findsOneWidget);
    expect(loader.loads, 1);
    await tester.tap(find.text('Return result'));
    await tester.pumpAndSettle();
    await second;
    await closeHost(tester, manager);
  });

  testWidgets('new runs select new versions and rollback reuses loaded code', (
    tester,
  ) async {
    final fixture = PackageFixture();
    final v2 = PackageFixture(version: '2.0.0', bytecodeId: 2);
    fixture.transport.packages.addAll(v2.transport.packages);
    final scopes = <MiniAppScope>[];
    final loader = TestDdmRuntime()
      ..entrypoint = (MiniAppScope scope) {
        scopes.add(scope);
        return TestApp(scope);
      };
    final manager = fixture.manager(loader, idleTimeout: Duration.zero);
    final navigator = await pumpHost(tester, manager);
    final first = navigator.push('/home', appId: 'hello');
    await tester.pumpAndSettle();
    fixture.catalog.releases['hello'] = v2.release;
    await tester.tap(find.text('Open detail'));
    await tester.pumpAndSettle();
    expect(find.text('hello:1.0.0:detail'), findsOneWidget);
    await tester.tap(find.text('Return result'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Return result'));
    await tester.pumpAndSettle();
    await first;
    final second = navigator.push('/home', appId: 'hello');
    await tester.pumpAndSettle();
    expect(find.text('hello:2.0.0:null'), findsOneWidget);
    await tester.tap(find.text('Return result'));
    await tester.pumpAndSettle();
    await second;
    fixture.catalog.releases['hello'] = fixture.release;
    final rollback = navigator.push('/home', appId: 'hello');
    await tester.pumpAndSettle();
    expect(find.text('hello:1.0.0:null'), findsOneWidget);
    expect(scopes.map((s) => s.version), ['1.0.0', '2.0.0', '1.0.0']);
    expect(loader.loads, 2);
    expect(scopes.first.sessionId, isNot(scopes.last.sessionId));
    expect(
      () => scopes.first.assets.bytes('message.txt'),
      throwsA(isA<MiniAppException>()),
    );
    await tester.tap(find.text('Return result'));
    await tester.pumpAndSettle();
    await rollback;
    await closeHost(tester, manager);
  });

  testWidgets('an invalid DDM entrypoint is never executed twice', (
    tester,
  ) async {
    final fixture = PackageFixture();
    final loader = TestDdmRuntime()..entrypoint = Object();
    final manager = fixture.manager(loader);
    final navigator = await pumpHost(tester, manager);
    for (var attempt = 0; attempt < 2; attempt++) {
      final failure = expectLater(
        navigator.push('/home', appId: 'hello'),
        throwsA(
          isA<MiniAppException>().having(
            (e) => e.code,
            'code',
            MiniAppErrorCode.invalidEntrypoint,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await failure;
    }
    expect(loader.loads, 1);
    expect(fixture.catalog.promoted, isEmpty);
    await closeHost(tester, manager);
  });

  testWidgets('a loader failure before VM entry can retry the same request', (
    tester,
  ) async {
    final fixture = PackageFixture();
    var first = true;
    final loader = TestDdmRuntime()
      ..entrypoint = ((MiniAppScope scope) => TestApp(scope))
      ..beforeLoad = () async {
        if (first) {
          first = false;
          throw const MiniAppDdmLoadException(
            state: MiniAppDdmLoadState.notEnteredVm,
            message: 'transient',
          );
        }
      };
    final manager = fixture.manager(loader);
    final navigator = await pumpHost(tester, manager);
    final result = navigator.push('/home', appId: 'hello');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(loader.loads, 2);
    await tester.tap(find.text('Return result'));
    await tester.pumpAndSettle();
    expect(await result, 'done');
    await closeHost(tester, manager);
  });

  test('prefetch installs once without executing dynamic code', () async {
    final fixture = PackageFixture();
    final loader = TestDdmRuntime();
    final manager = fixture.manager(loader);

    await manager.prefetch('hello');
    await manager.prefetch('hello');

    expect(fixture.transport.downloads, 1);
    expect(loader.loads, 0);
    await manager.close();
  });

  test('prefetch rejects a signed package for a different release before installation', () async {
    final fixture = PackageFixture();
    final loader = TestDdmRuntime();
    final manager = fixture.manager(loader);
    addTearDown(manager.close);
    final original = fixture.release;
    final mismatch = MiniAppRelease(
      appId: original.appId,
      version: '2.0.0',
      buildId: original.buildId,
      runtimeId: original.runtimeId,
      packageUri: original.packageUri,
      packageSha256: original.packageSha256,
      packageSize: original.packageSize,
    );
    fixture.catalog.releases[original.appId] = mismatch;

    await expectLater(
      manager.prefetch(original.appId),
      throwsA(
        isA<MiniAppException>().having(
          (error) => error.code,
          'code',
          MiniAppErrorCode.integrityFailed,
        ),
      ),
    );
    expect(await fixture.store.read(mismatch.cacheKey), isNull);
    expect(loader.loads, 0);
  });
}

class FailingCleanupApp extends TestApp {
  FailingCleanupApp(super.scope);
  int closes = 0;
  @override
  void onLifecycle(MiniAppLifecycleEvent event) {
    if (event.type == MiniAppLifecycleType.pageUnload ||
        event.type == MiniAppLifecycleType.appClose) {
      throw StateError('cleanup event failed');
    }
  }

  @override
  void close() {
    closes++;
    throw StateError('business cleanup failed');
  }
}

// Keep these loopback adapter checks independent of Flutter's Widget-test HTTP
// override; all other tests still use injected transports.
class _NetworkHttpOverrides extends HttpOverrides {}
