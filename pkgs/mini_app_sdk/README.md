# MiniApp SDK

Use the SDK to run trusted first-party mini-apps in a Flutter host with
Dart Dynamic Modules (DDM). Import `mini_app_sdk.dart` in a module to
implement an App, open pages and embed components. The host also imports
`mini_app_host.dart` to install the runtime and configure release selection,
storage and loading. See the [architecture guide](../../docs/architecture.md)
for the package and session lifecycle.

## Host integration

Create one manager for the host runtime. Install `MiniAppHost` above the
Navigator and pass the same `navigatorKey` to `MaterialApp` and `MiniAppHost`.

```dart
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:mini_app_protocol/mini_app_protocol.dart';
import 'package:mini_app_sdk/mini_app_host.dart';

MiniAppManager startHost({
  required Uri baseUri,
  required String runtimeId,
  required Directory cacheDirectory,
  required ManifestVerifier verifier,
  required Widget home,
}) {
  final navigatorKey = GlobalKey<NavigatorState>();
  final manager = MiniAppManager.http(
    baseUri: baseUri,
    runtimeId: runtimeId,
    cacheDirectory: cacheDirectory,
    verifier: verifier,
  );

  runApp(
    MaterialApp(
      navigatorKey: navigatorKey,
      builder: (context, child) => MiniAppHost(
        manager: manager,
        navigatorKey: navigatorKey,
        child: child!,
      ),
      home: home,
    ),
  );
  return manager;
}
```

Use the release service's base URL with a trailing slash. Supply the value
in `runtime_id` from the [build output](../mini_app_tool/README.md#outputs-and-recovery),
a writable cache directory and a `ManifestVerifier` from
[`mini_app_protocol`](../mini_app_protocol/README.md). The example host uses
a development-only HMAC verifier. See the [trust boundary](../../docs/architecture.md#trust-boundary)
before configuring a production host.

Use `manager.prefetch(appId)` to verify and install a package without loading
its code. When shutting down, unmount all hosts sharing the manager before
awaiting `manager.close()`. The manager waits for live references and
in-flight preparation to finish.

## Open a page

In the host's home widget, import `package:mini_app_sdk/mini_app_sdk.dart`
and open a page with an app ID and an absolute path. Pass arguments separately
from the path.

```dart
final result = await MiniAppNavigator.of(context).push<String>(
  '/home',
  appId: 'shop',
  args: const {'product': '42'},
);
```

The returned `Future<String?>` completes when the page calls
`MiniAppNavigator.of(context).pop(result)` or closes without a result.
Within a mini-app, omit `appId` to open another page in the same session.
Each push creates a page with its own result.

For an incoming link, parse the target in the host and pass the decoded
query values as arguments.

```dart
final target = MiniAppLocation.parse('miniapp://shop/home?product=42');
await MiniAppNavigator.of(context).push<String>(
  target.path,
  appId: target.appId,
  args: target.query,
);
```

`MiniAppLocation.parse` rejects invalid paths, duplicate query keys,
credentials, ports and fragments with `MiniAppErrorCode.invalidArguments`.
Its `query` map is read-only. Direct calls to `push` pass `args` to the
factory and lifecycle callbacks without serialization.

A running session opens the page directly. A cold start shows a splash
while the SDK prepares the page. Set `MiniAppHost.splashWidgetBuilder` to
display the current stage, a cancel button and a retry button when `retry`
is available. The transport returns complete packages, so `downloadProgress`
is null. Retrying keeps the original future pending. Cancelling returns
null. Preparation failures surface as `MiniAppException`.

## Implement an App

The DDM entry point returns a `MiniAppFactory`. Keep shared session state
on the App instance and page state in the page's widgets.

```dart
@pragma('dyn-module:entry-point')
Object? dynamicModuleEntrypoint() => createApp;

MiniApp createApp(MiniAppScope scope) => ShopApp(scope);

class ShopApp implements MiniApp {
  ShopApp(this.scope);
  final MiniAppScope scope;

  @override
  MiniPageFactory pageFactory(String route, {Object? args}) {
    if (route == '/home') {
      return (page) => ShopHome(args: args);
    }
    throw const MiniAppException(
      code: MiniAppErrorCode.routeNotFound,
      message: 'Unknown shop page',
    );
  }

  @override
  MiniPageSharedComponentFactory componentFactory(
    String route, {
    Object? args,
  }) {
    if (route == '/product-card') {
      return (page) => ProductCard(args: args, assets: page.scope.assets);
    }
    throw const MiniAppException(
      code: MiniAppErrorCode.componentNotFound,
      message: 'Unknown shop component',
    );
  }

  @override
  void onLifecycle(MiniAppLifecycleEvent event) {}

  @override
  void close() {}
}
```

Supply your own `ShopHome` and `ProductCard` widgets. Validate `args` in each
factory before returning a builder. For invalid arguments, throw a
`MiniAppException` with `MiniAppErrorCode.invalidArguments`.
Use `MiniPageContext.scope` for the owning App's resources and the widget's
`BuildContext` for navigation.

## Shared components and lifetime

Embed a component by its provider's app ID and route.

```dart
MiniAppComponent(
  appId: 'shop',
  route: '/product-card',
  args: const {'product': '42'},
);
```

Set `loadingBuilder` and `errorBuilder` to customize the inline placeholder
and preparation errors. The error builder receives a retry callback for
recoverable failures. Each mount has independent widget state. Components
use the [provider's session](../../docs/architecture.md#shared-components)
for assets and navigation.

`scope.assets.bytes('path')` returns a read-only view of a packaged asset.
Release any retained views in `close()`. New reads after cleanup fail with
`MiniAppErrorCode.scopeClosed`. Use `idleTimeout` on the manager to configure
how long an unreferenced session stays alive. See
[lifecycle and cleanup](../../docs/architecture.md#lifecycle-and-cleanup)
for the order of App and page callbacks.

## Verification

From the repository root, run `./tool/test.sh` for the
[workspace checks](../../CONTRIBUTING.md). On macOS with an installed iOS
Simulator, `./examples/mini_app_host/tool/test_ios_simulator.sh` runs those
checks and tests the [example host](../../examples/mini_app_host/README.md#automated-verification)
with real DDM modules online and offline.
