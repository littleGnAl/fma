# MiniApp SDK

Flutter DDM first-party mini-app runtime. `mini_app_sdk.dart` is the business
entry; `mini_app_host.dart` adds host installation and external adapters. Loader,
session, route container, queue, and reference management stay internal.
The SDK has no dependency on example packages. Examples supply business Widgets,
business UI exports, integration settings, and acceptance orchestration.

## Host integration

Create one manager for a host runtime, then install the Host above its Navigator:

```dart
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:mini_app_sdk/mini_app_host.dart';
import 'package:mini_app_sdk/mini_app_sdk.dart';

final navigatorKey = GlobalKey<NavigatorState>();
final manager = MiniAppManager.http(
  baseUri: Uri.parse('https://your-release-service.example/'),
  runtimeId: runtimeId, // Generated alongside the host and .fma packages.
  cacheDirectory: Directory(cachePath),
  verifier: manifestVerifier,
);

MaterialApp(
  navigatorKey: navigatorKey,
  builder: (context, child) => MiniAppHost(
    manager: manager,
    navigatorKey: navigatorKey,
    child: child!,
  ),
  home: const HostHome(),
);
```

The application supplies `runtimeId`, `cachePath`, and a `ManifestVerifier` from
`mini_app_protocol`. The demo uses a development-only HMAC verifier. Production
needs an asymmetric verifier; this runtime is not a third-party sandbox.

Within `HostHome`, open a page with:

```dart
final result = await MiniAppNavigator.of(context).push<String>(
  '/home',
  appId: 'shop',
  args: const {'product': '42'},
);
```

The Future waits for page return, not download completion. Preparation failures
are `MiniAppException`; cancelling the splash returns null. A customized
`splashWidgetBuilder` receives stages, an optional safe retry, and cancel.
`downloadProgress` is currently null: the transport returns complete packages,
not byte-progress events. Cached live Apps go directly to the page; a cold App
uses the SDK's internal splash route until ready. Retries retain the same Future.

`manager.prefetch(appId)` verifies and installs a package without loading code.
The owner must unmount its Hosts before awaiting `manager.close()`; close waits
for their live references and in-flight preparation. Removing one Host does not
close a manager shared by other Hosts.

## Implement an App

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
      return (page) => const ShopHome();
    }
    throw const MiniAppException(
      code: MiniAppErrorCode.routeNotFound,
      message: 'Unknown shop page',
    );
  }

  @override
  MiniPageSharedComponentFactory componentFactory(
    String route, {Object? args}
  ) {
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

`ShopHome` and `ProductCard` are business Widgets. Factory parameters select the
export; `MiniPageContext` contains only the owning `scope`. Validate arguments
inside factories. There is no Definition, Config, registration API, or manifest
route table. The `.fma` manifest still signs identity, runtime compatibility,
module and asset hashes. This SDK requires manifest schema 2 / host API 2.

App pages use `MiniAppNavigator.of(context).push('/detail', args: value)` and
`pop(result)`. An explicit `appId` selects an independent App in this Host's
navigation domain. Every push creates a new Page, even when it reuses an App;
there is no implicit stack reset, reLaunch, or old-page restoration. Requests
commit FIFO without waiting for older pages to close.

## Shared components and lifetime

```dart
MiniAppComponent(
  appId: 'shop',
  route: '/product-card',
  args: const {'product': '42'},
);
```

- Cold components use a local placeholder, never a navigation splash.
- Widget state is independent per mount. The providing App is shared within a
  consumer scope; its version is pinned until that consumer ends.
- Resources and default navigation belong to the provider. Explicit `appId`
  opens an independent App. A provider cannot pop its consumer's page.
- Page, component, and preparation references keep the App alive. A provider
  page survives removal of the component that opened it.
- With no references, an App is retained for five minutes by default, then gets
  `appClose`, `close()`, and resource release. `idleTimeout` configures retention.
  Loaded code/factories remain in the VM; the runtime does not unload bytecode.
- `assets.bytes('path')` returns a read-only view. Old scopes reject reads after
  close, but bytes already retained by business code cannot be forcibly freed.
- Lifecycle events are serialized per App. Visibility is aggregated across
  pages/components and host foreground state; component mounts invent no page
  events. Cleanup continues if business callbacks throw.

A live run locks its version. A new run resolves the release source; broken
candidates can fall back to the local healthy release. Promotion follows the
first visible frame (and `pageReady` for pages), not merely the download. This
is a startup checkpoint, not crash isolation for arbitrary business Widgets.

## Verification

From the repository root, `./tool/test.sh` resolves dependencies, runs static
analysis, and executes the package tests. SDK adapter tests live in
`test/runtime/` and use the public `mini_app_host.dart` entry.

For full verification, run
`./examples/mini_app_host/tool/test_mini_app_mvp.sh`. It includes the ordinary
checks, then builds real DDM modules and runs the online and offline Simulator
smoke, so there is no need to run both commands in sequence. An installed iOS
Simulator device is required. See the [workspace guide](https://github.com/littleGnAl/fma/blob/main/README.md) for
toolchain setup and manual commands.
