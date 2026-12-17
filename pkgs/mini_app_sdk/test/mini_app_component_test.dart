import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_app_sdk/mini_app_host.dart';
import 'package:mini_app_sdk/mini_app_sdk.dart';

import 'support/runtime_fixture.dart';
import 'support/test_app.dart';
import 'support/test_host.dart';

void main() {
  testWidgets('correcting component arguments recovers the same mount', (
    tester,
  ) async {
    final fixture = PackageFixture();
    final loader = TestDdmRuntime()
      ..entrypoint = (MiniAppScope scope) => ValidatingProvider(scope);
    final manager = fixture.manager(loader);
    final key = GlobalKey<NavigatorState>();
    final args = ValueNotifier<String>('invalid');
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: key,
        builder: (context, child) =>
            MiniAppHost(manager: manager, navigatorKey: key, child: child!),
        home: ValueListenableBuilder<String>(
          valueListenable: args,
          builder: (context, value, child) => MiniAppComponent(
            appId: 'hello',
            route: '/card',
            args: value,
            errorBuilder: (_, error, retry) => Text(error.code.name),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('invalidArguments'), findsOneWidget);
    args.value = 'valid';
    await tester.pumpAndSettle();
    expect(find.text('hello:valid:0'), findsOneWidget);
    expect(loader.loads, 1);
    await closeHost(tester, manager);
    args.dispose();
  });

  testWidgets('invalid component exports do not offer a loading retry', (
    tester,
  ) async {
    final fixture = PackageFixture();
    final loader = TestDdmRuntime()
      ..entrypoint = (MiniAppScope scope) => TestApp(scope);
    final manager = fixture.manager(loader);
    final key = GlobalKey<NavigatorState>();
    VoidCallback? offeredRetry;
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: key,
        builder: (context, child) =>
            MiniAppHost(manager: manager, navigatorKey: key, child: child!),
        home: MiniAppComponent(
          appId: 'hello',
          route: '/missing',
          errorBuilder: (context, error, retry) {
            offeredRetry = retry;
            return Text(error.code.name);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('componentNotFound'), findsOneWidget);
    expect(offeredRetry, isNull);
    await closeHost(tester, manager);
  });

  testWidgets(
    'component args update in place and each consumer pins a provider version',
    (tester) async {
      final fixture = PackageFixture();
      final next = PackageFixture(version: '2.0.0', bytecodeId: 2);
      fixture.transport.packages.addAll(next.transport.packages);
      final apps = <ProviderApp>[];
      final loader = TestDdmRuntime()
        ..entrypoint = (MiniAppScope scope) {
          final app = ProviderApp(scope);
          apps.add(app);
          return app;
        };
      final manager = fixture.manager(loader, idleTimeout: Duration.zero);
      final key = GlobalKey<NavigatorState>();
      final argument = ValueNotifier<String?>('one');
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: key,
          builder: (context, child) =>
              MiniAppHost(manager: manager, navigatorKey: key, child: child!),
          home: Scaffold(
            body: ValueListenableBuilder<String?>(
              valueListenable: argument,
              builder: (context, value, child) => value == null
                  ? const SizedBox()
                  : MiniAppComponent(
                      appId: 'hello',
                      route: '/card',
                      args: value,
                    ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('hello:one:0'));
      argument.value = 'two';
      await tester.pumpAndSettle();
      expect(find.text('hello:two:1'), findsOneWidget);
      expect(apps, hasLength(1));
      fixture.catalog.releases['hello'] = next.release;
      argument.value = null;
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 1));
      expect(apps.first.closed, isTrue);
      argument.value = 'three';
      await tester.pumpAndSettle();
      expect(apps.map((a) => a.scope.version), ['1.0.0', '1.0.0']);
      expect(loader.loads, 1);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      final navigator = await pumpHost(tester, manager);
      final result = navigator.push('/home', appId: 'hello');
      await tester.pumpAndSettle();
      expect(apps.last.scope.version, '2.0.0');
      navigator.pop();
      await tester.pumpAndSettle();
      await result;
      await closeHost(tester, manager);
      argument.dispose();
    },
  );

  testWidgets('changing component target ignores the old download completion', (
    tester,
  ) async {
    final fixture = PackageFixture(appId: 'old');
    fixture.add(PackageFixture(appId: 'new', bytecodeId: 2));
    final loader = TestDdmRuntime()
      ..entrypoint = (MiniAppScope scope) => ProviderApp(scope);
    final manager = fixture.manager(loader, idleTimeout: Duration.zero);
    await manager.prefetch('new');
    final download = Completer<void>();
    fixture.transport.beforeDownload = () => download.future;
    final target = ValueNotifier('old');
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: key,
        builder: (context, child) =>
            MiniAppHost(manager: manager, navigatorKey: key, child: child!),
        home: Scaffold(
          body: ValueListenableBuilder<String>(
            valueListenable: target,
            builder: (context, appId, child) => MiniAppComponent(
              appId: appId,
              route: '/card',
              args: 'card',
              loadingBuilder: (_) => const Text('Loading card'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Loading card'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    target.value = 'new';
    await tester.pumpAndSettle();
    expect(find.text('new:card:0'), findsOneWidget);
    download.complete();
    await tester.pumpAndSettle();
    expect(find.text('new:card:0'), findsOneWidget);
    expect(find.text('old:card:0'), findsNothing);
    await closeHost(tester, manager);
    target.dispose();
  });

  testWidgets(
    'provider navigation stays bound to provider and cannot pop its consumer',
    (tester) async {
      final fixture = PackageFixture(appId: 'consumer');
      fixture.add(PackageFixture(appId: 'provider', bytecodeId: 2));
      final denied = <MiniAppErrorCode>[];
      final providers = <NavigatingProvider>[];
      final loader = TestDdmRuntime()
        ..entrypoint = (MiniAppScope scope) {
          if (scope.appId == 'consumer') return ConsumerApp(scope);
          final provider = NavigatingProvider(scope, denied.add);
          providers.add(provider);
          return provider;
        };
      final manager = fixture.manager(loader);
      final navigator = await pumpHost(tester, manager);
      final consumer = navigator.push('/home', appId: 'consumer');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Close consumer'));
      await tester.pumpAndSettle();
      expect(denied, [MiniAppErrorCode.navigationDenied]);
      await tester.tap(find.text('Provider page'));
      await tester.pumpAndSettle();
      expect(find.text('provider:1.0.0:from-component'), findsOneWidget);
      await tester.tap(find.text('Return result'));
      await tester.pumpAndSettle();
      final independent = navigator.push(
        '/home',
        appId: 'provider',
        args: 'independent',
      );
      await tester.pumpAndSettle();
      expect(find.text('provider:1.0.0:independent'), findsOneWidget);
      expect(providers, hasLength(2));
      expect(
        providers.first.scope.sessionId,
        isNot(providers.last.scope.sessionId),
      );
      expect(loader.loads, 2);
      await tester.tap(find.text('Return result'));
      await tester.pumpAndSettle();
      await independent;
      navigator.pop();
      await tester.pumpAndSettle();
      await consumer;
      await closeHost(tester, manager);
    },
  );

  testWidgets('a provider page survives removal of its originating component', (
    tester,
  ) async {
    final fixture = PackageFixture(appId: 'consumer');
    fixture.add(PackageFixture(appId: 'provider', bytecodeId: 2));
    final showComponent = ValueNotifier(true);
    late NavigatingProvider provider;
    final loader = TestDdmRuntime()
      ..entrypoint = (MiniAppScope scope) {
        if (scope.appId == 'consumer') {
          return ConsumerApp(scope, showComponent: showComponent);
        }
        return provider = NavigatingProvider(scope, (_) {});
      };
    final manager = fixture.manager(loader, idleTimeout: Duration.zero);
    final navigator = await pumpHost(tester, manager);
    final consumer = navigator.push('/home', appId: 'consumer');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Provider page'));
    await tester.pumpAndSettle();
    showComponent.value = false;
    await tester.pumpAndSettle();
    expect(provider.closed, isFalse);
    expect(provider.scope.assets.bytes('message.txt'), [65]);
    expect(find.text('provider:1.0.0:from-component'), findsOneWidget);
    await tester.tap(find.text('Return result'));
    await tester.pumpAndSettle();
    expect(provider.closed, isTrue);
    navigator.pop();
    await tester.pumpAndSettle();
    await consumer;
    await closeHost(tester, manager);
    showComponent.dispose();
  });

  testWidgets('cross-App component cycles fail inside the component slot', (
    tester,
  ) async {
    final fixture = PackageFixture(appId: 'a');
    fixture.add(PackageFixture(appId: 'b', bytecodeId: 2));
    final loader = TestDdmRuntime()
      ..entrypoint = (MiniAppScope scope) => LoopApp(scope);
    final manager = fixture.manager(loader);
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: key,
        builder: (context, child) =>
            MiniAppHost(manager: manager, navigatorKey: key, child: child!),
        home: const Scaffold(
          body: MiniAppComponent(appId: 'a', route: '/card'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('componentDependencyCycle'), findsOneWidget);
    expect(loader.loads, 2);
    await closeHost(tester, manager);
  });

  testWidgets(
    'component mounts share the provider App, not Widget state or page events',
    (tester) async {
      final fixture = PackageFixture();
      final apps = <ProviderApp>[];
      final loader = TestDdmRuntime()
        ..entrypoint = (MiniAppScope scope) {
          final app = ProviderApp(scope);
          apps.add(app);
          return app;
        };
      final manager = fixture.manager(loader);
      final key = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: key,
          builder: (context, child) =>
              MiniAppHost(manager: manager, navigatorKey: key, child: child!),
          home: const Scaffold(
            body: Column(
              children: [
                MiniAppComponent(appId: 'hello', route: '/card', args: 'one'),
                MiniAppComponent(appId: 'hello', route: '/card', args: 'two'),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('hello:one:0'), findsOneWidget);
      expect(find.text('hello:two:0'), findsOneWidget);
      await tester.tap(find.text('hello:one:0'));
      await tester.pump();
      expect(find.text('hello:one:1'), findsOneWidget);
      expect(find.text('hello:two:0'), findsOneWidget);
      expect(apps, hasLength(1));
      expect(
        apps.single.events.where((e) => e == MiniAppLifecycleType.appLaunch),
        hasLength(1),
      );
      expect(
        apps.single.events,
        isNot(contains(MiniAppLifecycleType.pageLoad)),
      );
      expect(loader.loads, 1);
      await tester.pumpWidget(const SizedBox.shrink());
      await manager.close();
      expect(apps.single.closed, isTrue);
      expect(
        () => apps.single.scope.assets.bytes('message.txt'),
        throwsA(isA<MiniAppException>()),
      );
    },
  );
}

class ProviderApp extends TestApp {
  ProviderApp(super.scope);
  final events = <MiniAppLifecycleType>[];
  bool closed = false;

  @override
  MiniPageSharedComponentFactory componentFactory(
    String route, {
    Object? args,
  }) =>
      (context) => CounterCard(label: '${context.scope.appId}:$args');

  @override
  FutureOr<void> onLifecycle(MiniAppLifecycleEvent event) {
    events.add(event.type);
  }

  @override
  FutureOr<void> close() {
    closed = true;
  }
}

class ValidatingProvider extends ProviderApp {
  ValidatingProvider(super.scope);
  @override
  MiniPageSharedComponentFactory componentFactory(
    String route, {
    Object? args,
  }) {
    if (args != 'valid') {
      throw const MiniAppException(
        code: MiniAppErrorCode.invalidArguments,
        message: 'Expected valid arguments',
      );
    }
    return super.componentFactory(route, args: args);
  }
}

class CounterCard extends StatefulWidget {
  const CounterCard({super.key, required this.label});
  final String label;
  @override
  State<CounterCard> createState() => _CounterCardState();
}

class _CounterCardState extends State<CounterCard> {
  int count = 0;
  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () => setState(() {
      count++;
    }),
    child: Text('${widget.label}:$count'),
  );
}

class ConsumerApp extends TestApp {
  ConsumerApp(super.scope, {this.showComponent});
  final ValueNotifier<bool>? showComponent;
  @override
  MiniPageFactory pageFactory(String route, {Object? args}) => (_) {
    const component = MiniAppComponent(appId: 'provider', route: '/card');
    return Scaffold(
      body: showComponent == null
          ? component
          : ValueListenableBuilder<bool>(
              valueListenable: showComponent!,
              builder: (context, shown, child) =>
                  shown ? component : const Text('Consumer'),
            ),
    );
  };
}

class NavigatingProvider extends ProviderApp {
  NavigatingProvider(super.scope, this.onDenied);
  final void Function(MiniAppErrorCode) onDenied;
  @override
  MiniPageSharedComponentFactory componentFactory(
    String route, {
    Object? args,
  }) =>
      (_) => Builder(
        builder: (context) => Column(
          children: [
            TextButton(
              onPressed: () =>
                  MiniAppNavigator.of(context)
                      .push('/home', args: 'from-component'),
              child: const Text('Provider page'),
            ),
            TextButton(
              onPressed: () {
                try {
                  MiniAppNavigator.of(context).pop();
                } on MiniAppException catch (error) {
                  onDenied(error.code);
                }
              },
              child: const Text('Close consumer'),
            ),
          ],
        ),
      );
}

class LoopApp extends TestApp {
  LoopApp(super.scope);
  @override
  MiniPageSharedComponentFactory componentFactory(
    String route, {
    Object? args,
  }) =>
      (_) => MiniAppComponent(
        appId: scope.appId == 'a' ? 'b' : 'a',
        route: '/card',
        errorBuilder: (context, error, retry) => Text(error.code.name),
      );
}
