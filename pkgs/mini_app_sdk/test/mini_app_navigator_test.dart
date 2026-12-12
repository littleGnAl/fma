import 'dart:io';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_app_sdk/mini_app_host.dart';
import 'package:mini_app_sdk/mini_app_sdk.dart';

import 'support/runtime_fixture.dart';
import 'support/test_app.dart';
import 'support/test_host.dart';

void main() {
  testWidgets(
    'external URI navigation preserves root routes and rejects ambiguous queries',
    (tester) async {
      final location = MiniAppLocation.parse('miniapp://hello/?id=42');
      final fixture = PackageFixture();
      final manager = fixture.manager(
        TestDdmRuntime()..entrypoint = (MiniAppScope scope) => TestApp(scope),
      );
      final navigator = await pumpHost(tester, manager);
      final result = navigator.push(
        location.path,
        appId: location.appId,
        args: location.query,
      );
      await tester.pumpAndSettle();
      expect(find.text('hello:1.0.0:{id: 42}'), findsOneWidget);
      expect(() => location.query['id'] = 'changed', throwsUnsupportedError);
      expect(
        () => MiniAppLocation.parse('miniapp://hello/home?id=1&id=2'),
        throwsA(
          isA<MiniAppException>().having(
            (e) => e.code,
            'code',
            MiniAppErrorCode.invalidArguments,
          ),
        ),
      );
      navigator.pop();
      await tester.pumpAndSettle();
      await result;
      await closeHost(tester, manager);
    },
  );

  testWidgets(
    'removing the invoking Widget cancels preparation and unblocks the queue',
    (tester) async {
      final fixture = PackageFixture(appId: 'slow');
      fixture.add(PackageFixture(appId: 'cached', bytecodeId: 2));
      final manager = fixture.manager(
        TestDdmRuntime()..entrypoint = (MiniAppScope scope) => TestApp(scope),
      );
      await manager.prefetch('cached');
      final download = Completer<void>();
      fixture.transport.beforeDownload = () => download.future;
      final showCaller = ValueNotifier(true);
      late MiniAppNavigator caller;
      late MiniAppNavigator host;
      final key = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: key,
          builder: (context, child) =>
              MiniAppHost(manager: manager, navigatorKey: key, child: child!),
          home: Builder(
            builder: (context) {
              host = MiniAppNavigator.of(context);
              return ValueListenableBuilder<bool>(
                valueListenable: showCaller,
                builder: (_, shown, child) => shown
                    ? Builder(
                        builder: (context) {
                          caller = MiniAppNavigator.of(context);
                          return const Text('Caller');
                        },
                      )
                    : const Text('Host'),
              );
            },
          ),
        ),
      );
      var cancelled = false;
      final first = caller.push('/home', appId: 'slow').then((value) {
        cancelled = true;
        return value;
      });
      final second = host.push('/home', appId: 'cached');
      await tester.pump();
      showCaller.value = false;
      await tester.pumpAndSettle();
      expect(cancelled, isTrue);
      expect(await first, isNull);
      expect(find.text('cached:1.0.0:null'), findsOneWidget);
      download.complete();
      await tester.pumpAndSettle();
      expect(find.text('slow:1.0.0:null'), findsNothing);
      host.pop();
      await tester.pumpAndSettle();
      await second;
      await closeHost(tester, manager);
      showCaller.dispose();
    },
  );

  testWidgets(
    'a background launch waits for a visible frame before pageReady',
    (tester) async {
      final fixture = PackageFixture();
      final events = <MiniAppLifecycleType>[];
      final loader = TestDdmRuntime()
        ..entrypoint = (MiniAppScope scope) => TestApp(
          scope,
          onEvent: (event) {
            events.add(event.type);
          },
        );
      final manager = fixture.manager(loader);
      final navigator = await pumpHost(tester, manager);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      addTearDown(
        () => tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        ),
      );
      final result = navigator.push('/home', appId: 'hello');
      await tester.pumpAndSettle();
      expect(events, isNot(contains(MiniAppLifecycleType.appShow)));
      expect(events, isNot(contains(MiniAppLifecycleType.pageReady)));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(
        events.where((e) => e == MiniAppLifecycleType.pageReady),
        hasLength(1),
      );
      navigator.pop();
      await tester.pumpAndSettle();
      await result;
      await closeHost(tester, manager);
    },
  );

  testWidgets('splash reflects downloading and code loading stages', (
    tester,
  ) async {
    final fixture = PackageFixture();
    final download = Completer<void>();
    final loading = Completer<void>();
    fixture.transport.beforeDownload = () => download.future;
    final loader = TestDdmRuntime()
      ..beforeLoad = (() => loading.future)
      ..entrypoint = (MiniAppScope scope) => TestApp(scope);
    final manager = fixture.manager(loader);
    final key = GlobalKey<NavigatorState>();
    late MiniAppNavigator navigator;
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: key,
        builder: (context, child) => MiniAppHost(
          manager: manager,
          navigatorKey: key,
          splashWidgetBuilder: (context, splash) => Text(splash.stage.name),
          child: child!,
        ),
        home: Builder(
          builder: (context) {
            navigator = MiniAppNavigator.of(context);
            return const Text('Host');
          },
        ),
      ),
    );
    final result = navigator.push('/home', appId: 'hello');
    await tester.pumpAndSettle();
    expect(find.text('downloading'), findsOneWidget);
    download.complete();
    await tester.pumpAndSettle();
    expect(find.text('loading'), findsOneWidget);
    loading.complete();
    await tester.pumpAndSettle();
    navigator.pop();
    await tester.pumpAndSettle();
    await result;
    await closeHost(tester, manager);
  });

  testWidgets(
    'queued pushes commit in order without merging duplicate results',
    (tester) async {
      final fixture = PackageFixture(appId: 'slow');
      fixture.add(PackageFixture(appId: 'cached', bytecodeId: 2));
      final loader = TestDdmRuntime()
        ..entrypoint = (MiniAppScope scope) => TestApp(scope);
      final manager = fixture.manager(loader);
      await manager.prefetch('cached');
      final download = Completer<void>();
      fixture.transport.beforeDownload = () => download.future;
      final navigator = await pumpHost(tester, manager);
      var firstClosed = false;
      final first = navigator.push('/home', appId: 'slow').then((value) {
        firstClosed = true;
        return value;
      });
      final second = navigator.push('/home', appId: 'cached', args: 'second');
      final third = navigator.push('/home', appId: 'cached', args: 'third');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('cached:1.0.0:second'), findsNothing);
      download.complete();
      await tester.pumpAndSettle();
      expect(firstClosed, isFalse);
      expect(find.text('cached:1.0.0:third'), findsOneWidget);
      navigator.pop('third');
      await tester.pumpAndSettle();
      expect(await third, 'third');
      expect(find.text('cached:1.0.0:second'), findsOneWidget);
      navigator.pop('second');
      await tester.pumpAndSettle();
      expect(await second, 'second');
      expect(firstClosed, isFalse);
      expect(find.text('slow:1.0.0:null'), findsOneWidget);
      navigator.pop('first');
      await tester.pumpAndSettle();
      expect(await first, 'first');
      expect(loader.loads, 2);
      await closeHost(tester, manager);
    },
  );

  testWidgets(
    'navigation rejects invalid targets and disposed source handles',
    (tester) async {
      final fixture = PackageFixture();
      final manager = fixture.manager(TestDdmRuntime());
      final navigator = await pumpHost(tester, manager);
      final invalid = isA<MiniAppException>().having(
        (e) => e.code,
        'code',
        MiniAppErrorCode.invalidArguments,
      );
      await expectLater(navigator.push('/home'), throwsA(invalid));
      await expectLater(navigator.push('/home', appId: ''), throwsA(invalid));
      await expectLater(
        navigator.push('/home?x=1', appId: 'hello'),
        throwsA(
          isA<MiniAppException>().having(
            (e) => e.code,
            'code',
            MiniAppErrorCode.invalidRoute,
          ),
        ),
      );
      expect(
        () => navigator.pop(),
        throwsA(
          isA<MiniAppException>().having(
            (e) => e.code,
            'code',
            MiniAppErrorCode.navigationDenied,
          ),
        ),
      );
      await closeHost(tester, manager);
      await expectLater(
        navigator.push('/home', appId: 'hello'),
        throwsA(
          isA<MiniAppException>().having(
            (e) => e.code,
            'code',
            MiniAppErrorCode.sourceDisposed,
          ),
        ),
      );
    },
  );

  testWidgets('in-app page transitions do not hide and relaunch the App', (
    tester,
  ) async {
    final fixture = PackageFixture();
    final events = <MiniAppLifecycleType>[];
    final loader = TestDdmRuntime()
      ..entrypoint = (MiniAppScope scope) => TestApp(
        scope,
        onEvent: (event) {
          events.add(event.type);
        },
      );
    final manager = fixture.manager(loader);
    final navigator = await pumpHost(tester, manager);
    final result = navigator.push('/home', appId: 'hello');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open detail'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Return result'));
    await tester.pumpAndSettle();
    expect(
      events.where((e) => e == MiniAppLifecycleType.appShow),
      hasLength(1),
    );
    expect(events, isNot(contains(MiniAppLifecycleType.appHide)));
    await tester.tap(find.text('Return result'));
    await tester.pumpAndSettle();
    await result;
    expect(
      events.where((e) => e == MiniAppLifecycleType.appHide),
      hasLength(1),
    );
    await closeHost(tester, manager);
  });

  testWidgets('a child page returns without completing its parent result', (
    tester,
  ) async {
    final fixture = PackageFixture();
    final loader = TestDdmRuntime()
      ..entrypoint = (MiniAppScope scope) => TestApp(scope);
    final manager = fixture.manager(loader);
    final navigator = await pumpHost(tester, manager);
    var closed = false;
    final parent = navigator.push('/home', appId: 'hello', args: 'parent').then(
      (r) {
        closed = true;
        return r;
      },
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open detail'));
    await tester.pumpAndSettle();
    expect(find.text('hello:1.0.0:detail'), findsOneWidget);
    await tester.tap(find.text('Return result'));
    await tester.pumpAndSettle();
    expect(closed, isFalse);
    expect(find.text('hello:1.0.0:parent'), findsOneWidget);
    await tester.tap(find.text('Return result'));
    await tester.pumpAndSettle();
    expect(await parent, 'done');
    await closeHost(tester, manager);
  });

  testWidgets('A to B to A reuses App state and creates LIFO pages', (
    tester,
  ) async {
    final fixture = PackageFixture(appId: 'a');
    fixture.add(PackageFixture(appId: 'b', bytecodeId: 2));
    final apps = <TestApp>[];
    final loader = TestDdmRuntime()
      ..entrypoint = (MiniAppScope scope) {
        final app = TestApp(scope);
        apps.add(app);
        return app;
      };
    final manager = fixture.manager(loader);
    final navigator = await pumpHost(tester, manager);
    final first = navigator.push('/home', appId: 'a', args: 'first');
    await tester.pumpAndSettle();
    final second = navigator.push('/home', appId: 'b', args: 'second');
    await tester.pumpAndSettle();
    final third = navigator.push('/home', appId: 'a', args: 'third');
    await tester.pumpAndSettle();
    expect(find.text('a:1.0.0:third'), findsOneWidget);
    expect(apps.map((a) => a.scope.appId), ['a', 'b']);
    await tester.tap(find.text('Return result'));
    await tester.pumpAndSettle();
    expect(await third, 'done');
    expect(find.text('b:1.0.0:second'), findsOneWidget);
    await tester.tap(find.text('Return result'));
    await tester.pumpAndSettle();
    expect(await second, 'done');
    expect(find.text('a:1.0.0:first'), findsOneWidget);
    await tester.tap(find.text('Return result'));
    await tester.pumpAndSettle();
    expect(await first, 'done');
    await closeHost(tester, manager);
  });

  testWidgets('disposing the host during download cancels the pending splash', (
    tester,
  ) async {
    final fixture = PackageFixture();
    final download = Completer<void>();
    fixture.transport.beforeDownload = () => download.future;
    final loader = TestDdmRuntime()
      ..entrypoint = (MiniAppScope scope) => TestApp(scope);
    final manager = fixture.manager(loader);
    final navigator = await pumpHost(tester, manager);
    final result = navigator.push('/home', appId: 'hello');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Opening hello'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    expect(await result, isNull);
    download.complete();
    await manager.close();
    await tester.pumpAndSettle();
    expect(fixture.catalog.promoted, isEmpty);
  });

  testWidgets('cancelled preparation never pushes its late page', (
    tester,
  ) async {
    final fixture = PackageFixture();
    final download = Completer<void>();
    fixture.transport.beforeDownload = () => download.future;
    final loader = TestDdmRuntime()
      ..entrypoint = (MiniAppScope scope) => TestApp(scope);
    final manager = fixture.manager(loader);
    final navigator = await pumpHost(tester, manager);
    final result = navigator.push('/home', appId: 'hello');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pageBack();
    await tester.pump(const Duration(milliseconds: 350));
    expect(await result, isNull);
    download.complete();
    await tester.pumpAndSettle();
    expect(find.text('Host'), findsOneWidget);
    expect(find.text('Return result'), findsNothing);
    await closeHost(tester, manager);
  });

  testWidgets(
    'unknown routes fail without promoting or poisoning a valid App',
    (tester) async {
      final fixture = PackageFixture();
      final loader = TestDdmRuntime()
        ..entrypoint = (MiniAppScope scope) => TestApp(scope);
      final manager = fixture.manager(loader);
      final navigator = await pumpHost(tester, manager);
      final failed = expectLater(
        navigator.push('/missing', appId: 'hello'),
        throwsA(
          isA<MiniAppException>().having(
            (e) => e.code,
            'code',
            MiniAppErrorCode.routeNotFound,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await failed;
      expect(fixture.catalog.promoted, isEmpty);
      final success = navigator.push('/home', appId: 'hello');
      await tester.pumpAndSettle();
      expect(fixture.catalog.promoted, hasLength(1));
      expect(loader.loads, 1);
      await tester.tap(find.text('Return result'));
      await tester.pumpAndSettle();
      await success;
      await closeHost(tester, manager);
    },
  );

  testWidgets('retry keeps the original page result Future pending', (
    tester,
  ) async {
    final fixture = PackageFixture();
    var failDownload = true;
    fixture.transport.beforeDownload = () async {
      if (failDownload) throw const SocketException('offline');
    };
    final loader = TestDdmRuntime()
      ..entrypoint = (MiniAppScope scope) => TestApp(scope);
    final manager = fixture.manager(loader);
    final key = GlobalKey<NavigatorState>();
    late MiniAppNavigator navigator;
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: key,
        builder: (context, child) => MiniAppHost(
          manager: manager,
          navigatorKey: key,
          splashWidgetBuilder: (context, splash) => Scaffold(
            body: Column(
              children: [
                Text(splash.error == null ? 'Preparing' : 'Download failed'),
                if (splash.retry != null)
                  TextButton(
                    onPressed: splash.retry,
                    child: const Text('Retry'),
                  ),
              ],
            ),
          ),
          child: child!,
        ),
        home: Builder(
          builder: (context) {
            navigator = MiniAppNavigator.of(context);
            return const Text('Host');
          },
        ),
      ),
    );
    var completed = false;
    Object? failure;
    final result = navigator
        .push<String>('/home', appId: 'hello')
        .then(
          (value) {
            completed = true;
            return value;
          },
          onError: (Object error) {
            completed = true;
            failure = error;
            return null;
          },
        );
    await tester.pumpAndSettle();
    expect(completed, isFalse);
    expect(find.text('Download failed'), findsOneWidget);
    failDownload = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(completed, isFalse);
    await tester.tap(find.text('Return result'));
    await tester.pumpAndSettle();
    expect(await result, 'done');
    expect(failure, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await manager.close();
  });

  testWidgets(
    'push waits for its page result and supplies App scope and args',
    (tester) async {
      final fixture = PackageFixture();
      final loader = TestDdmRuntime()
        ..entrypoint = (MiniAppScope scope) => TestApp(scope);
      final manager = fixture.manager(loader);
      final navigatorKey = GlobalKey<NavigatorState>();
      late MiniAppNavigator navigator;
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigatorKey,
          builder: (context, child) => MiniAppHost(
            manager: manager,
            navigatorKey: navigatorKey,
            child: child!,
          ),
          home: Builder(
            builder: (context) {
              navigator = MiniAppNavigator.of(context);
              return const Text('Host');
            },
          ),
        ),
      );

      var completed = false;
      final result = navigator
          .push<String>('/home', appId: 'hello', args: 'target')
          .then((value) {
            completed = true;
            return value;
          });
      await tester.pumpAndSettle();
      expect(find.text('hello:1.0.0:target'), findsOneWidget);
      expect(completed, isFalse);
      await tester.tap(find.text('Return result'));
      await tester.pumpAndSettle();
      expect(await result, 'done');
      expect(find.text('Host'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await manager.close();
    },
  );
}
