# MiniApp SDK contract and acceptance criteria

Drafted on 2026-09-16. The 2026-10-28 review confirmed the SDK migration
for decisions B1, B2 and B3. The draft names and earlier class names below
record design history. For current integration details see the
[SDK guide](../../pkgs/mini_app_sdk/README.md) and
[build tool guide](../../pkgs/mini_app_tool/README.md).

Background includes the [framework design](flutter-ddm-mini-app-framework-design.md),
[navigation research](mini-app-navigator-industry-contracts.md) and
[session lifecycle comparison](mini-app-runtime-reuse-lifecycle-alignment.md).

## 1. Scope

The design settled on four `MiniApp` methods. Each page or component
factory accepts a route and arguments. Builders receive a `MiniPageContext`
with the owning app's scope. Navigation comes from
`MiniAppNavigator.of(BuildContext)`. The runtime manages preparation,
splash UI, cancellation, retries and cleanup.

Standalone apps can resume while alive. Components bind to a provider in
the consumer's scope. Hiding UI preserves mounted resources. A component
cannot pop its consumer's page. Requests commit in order and can share
preparation work.

The scope excludes business-level `reLaunch`, reset, implicit stack
clearing, replace, tabs, context-free navigation, route-based subpackage
lookup and new HTTP, storage or UpdateManager APIs. Replacing a splash
with its destination remains in scope. An explicit app update or restart
is a separate future operation. Version pinning, verification, offline use
and fallback remain acceptance requirements.

## 2. App, page and component interfaces

The definitions use Flutter's own widget, context and key types.

```dart
import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/widgets.dart';

typedef MiniAppFactory = MiniApp Function(MiniAppScope scope);
typedef MiniPageFactory = Widget Function(MiniPageContext context);
typedef MiniPageSharedComponentFactory = Widget Function(
  MiniPageContext context,
);

abstract interface class MiniApp {
  MiniPageFactory pageFactory(String route, {Object? args});

  FutureOr<void> onLifecycle(MiniAppLifecycleEvent event);

  FutureOr<void> close();

  MiniPageSharedComponentFactory componentFactory(
    String route, {
    Object? args,
  });
}

abstract interface class MiniPageContext {
  MiniAppScope get scope;
}

abstract interface class MiniAppScope {
  String get appId;
  String get version;
  String get sessionId;
  String get packageHash;
  MiniAppAssets get assets;
}

abstract interface class MiniAppAssets {
  Uint8List bytes(String path);
}
```

- The host supplies scope. Its four string fields stay fixed for the
  session. The host tracks build ID, runtime ID and install location in
  its artifact records.
- Page and component routes have separate namespaces. Factories validate
  arguments and return builders. Unknown names yield `routeNotFound` or
  `componentNotFound`. Invalid inputs yield `invalidArguments`. These
  errors leave an otherwise healthy release available.
- The factory captures `args`. Callers must keep the meaning of those
  values stable. The SDK does not deep-copy arbitrary objects or promise
  serialization across private types.
- Asset names are relative to the provider's assets root. Absolute paths
  and traversal are forbidden. Missing files yield `assetNotFound`.
- Preparation makes bytes available synchronously through read-only views.
  Reading from a closed scope yields `scopeClosed`. The framework cannot
  revoke bytes already held by application code.
- Active consumers govern the lifetime of decoded assets. Retaining a
  factory or VM library need not keep every asset in memory.

The DDM entry point returns a creator.

```dart
@pragma('dyn-module:entry-point')
Object? dynamicModuleEntrypoint() => createApp;

MiniApp createApp(MiniAppScope scope) => ShopApp(scope);
```

`ShopApp` is application code. The host obtains one creator per immutable
artifact. Warm starts reuse the app. After eviction, a new session calls
the creator again without reloading the same bytecode.

## 3. Lifecycle

A `pageId` distinguishes two instances of the same route. The app already
holds its identity, version and session in scope.

```dart
enum MiniAppLifecycleType {
  appLaunch,
  appShow,
  appHide,
  appClose,
  pageLoad,
  pageShow,
  pageReady,
  pageHide,
  pageUnload,
}

final class MiniAppLifecycleEvent {
  const MiniAppLifecycleEvent.app(this.type)
    : assert(
        type == MiniAppLifecycleType.appLaunch ||
        type == MiniAppLifecycleType.appShow ||
        type == MiniAppLifecycleType.appHide ||
        type == MiniAppLifecycleType.appClose,
      ),
      pageId = null,
      route = null,
      args = null;

  const MiniAppLifecycleEvent.page({
    required this.type,
    required String pageId,
    required String route,
    this.args,
  }) : assert(
         type == MiniAppLifecycleType.pageLoad ||
         type == MiniAppLifecycleType.pageShow ||
         type == MiniAppLifecycleType.pageReady ||
         type == MiniAppLifecycleType.pageHide ||
         type == MiniAppLifecycleType.pageUnload,
       ),
       pageId = pageId,
       route = route;

  final MiniAppLifecycleType type;
  final String? pageId;
  final String? route;
  final Object? args;
}
```

The framework serializes `onLifecycle` calls within a session. Constructor
assertions help during development. The host must also supply valid event
kinds and fields in release builds.

| Event | Meaning |
| --- | --- |
| `appLaunch` | Once after creation. Await it before resolving any page or component. |
| `appShow` / `appHide` | The session gains its first visible surface or loses its last, accounting for the host foreground state. |
| `pageLoad` | Once per page after factory resolution and before building. |
| `pageShow` / `pageHide` | The page becomes visible, is covered or follows the host into the background. |
| `pageReady` | End of the first rendered frame. Skip if canceled earlier. |
| `pageUnload` | The page unmounts. Covering it is insufficient. |
| `appClose` | Once during orderly shutdown, before `close`. |

Finish pages, components and operations, emit `appHide` if needed, deliver
`appClose`, call `close`, invalidate scope and release host references.
Continue host cleanup even if callbacks throw. Use `appClose` for notice
and `close` for cleanup. Forced termination can skip all final callbacks.

A component-only session gets no synthetic page events. Count visible
containers after a route commits so a replacement produces no false
hide/show pair. A second component does not repeat launch or show.
Hidden mounts retain resources. Pending work alone contributes no UI.

## 4. Navigation

### 4.1 Signatures and errors

```dart
abstract interface class MiniAppNavigator {
  Future<T?> push<T extends Object?>(
    String route, {
    String? appId,
    Object? args,
  });

  void pop<T extends Object?>([T? result]);
}
```

`static MiniAppNavigator of(BuildContext context)` resolves the closest
SDK binding. If absent, it throws `navigatorUnavailable`. There is no
fallback to the host root navigator. Saved handles expire on unmount.

`push` reports validation and preparation failures through its future.
Invalid `of` and `pop` calls throw `MiniAppException` synchronously.

A route starts with `/` and excludes queries, fragments and traversal.
The app can implement `/` as an ordinary route. There is no implicit home
page. An empty `appId` is invalid. The catalog and signed identity determine
valid spelling and case.

A committed request waits for the destination's result. Covering the page,
hiding the app or retaining a session leaves the future pending.
Cancellation before commit returns `null`. Terminal preparation failure
completes with an error. Each request completes once.

### 4.2 B1 — Choosing a session and page

Each successful push creates a page. A navigation domain returns in LIFO
order. In `A/home → B/home → A/detail`, the last step can resume A and
create a new detail page. Popping it reveals B's home. A's original home
remains on the stack.

| Caller | `appId` | Target session |
| --- | --- | --- |
| A page | Omitted | Bound A session |
| A page | A | Standalone A, reused if live |
| A component inside B | Omitted | A provider scoped to B |
| A component inside B | A | Standalone A |
| A component inside B | B | Standalone B, leaving the component bound to A |
| Host without an app binding | Required | Selected standalone app |

An app ID identifies an app. Reuse requires the same user and host runtime
domain. Standalone and component sessions can have independent state and
pinned versions while sharing loaded immutable code.

### 4.3 B2 — Returning from a root page

`pop` returns from the current eligible mini app page to the previous page,
the originating app or the host. If no destination exists, it reports
`navigationDenied`. This completes the page result and can leave the app
idle in cache.

Check the actual session and navigation domain. A component bound to A
can pop only a controllable top page belonging to that A session. To close
B, the component sends an event to B. A matching app ID in another
session does not grant permission. System back and host navigation stay
under host control.

### 4.4 Ordering and cancellation

Commit valid pushes within one domain in arrival order. Independent domains
can progress concurrently. Advance the queue on commit, final failure or
cancellation, without waiting for the previous page to pop.

Preparation can be shared. Results and cancellation remain per request,
even for identical routes and arguments. Unmounting a source before commit
cancels its request with `null` and prevents a late push. Reusing an expired
handle reports `sourceDisposed`. A later push leaves earlier requests intact.

## 5. Host integration and splash UI

### 5.1 Installing the host

The SDK supplies the `MiniAppHost` widget through its host entry point.

```dart
MiniAppHost({
  Key? key,
  required MiniAppManager manager,
  required GlobalKey<NavigatorState> navigatorKey,
  required Widget child,
  MiniAppSplashWidgetBuilder? splashWidgetBuilder,
});
```

The host owns the manager. `MiniAppManager.http` assembles the catalog,
package management, file cache, signing checks and DDM adapter from the
release source, runtime ID, cache directory and verification settings.
The host can replace adapters when needed. Removing `MiniAppHost` cancels
its own requests and mounts. The owner releases the manager when ending
the runtime.

One `navigatorKey` identifies one domain. The host observes system back
and external removal of managed routes, releases their resources and leaves
unrelated routes alone. Conflicting installations on the same key must fail.

```dart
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

`manager`, `navigatorKey` and `HostHome` belong to the integrating app.
Descendants can call
`MiniAppNavigator.of(context).push('/home', appId: 'shop')`. The example
shows placement for this navigator configuration. Other Router arrangements
require separate validation.

### 5.2 Splash inputs

```dart
typedef MiniAppSplashWidgetBuilder = Widget Function(
  BuildContext context,
  MiniAppSplashContext splash,
);

enum MiniAppPreparationStage {
  resolving,
  downloading,
  verifying,
  installing,
  loading,
  creating,
  resolvingPage,
  awaitingRetry,
}

abstract interface class MiniAppSplashContext {
  String get appId;
  String get route;
  MiniAppPreparationStage get stage;
  double? get downloadProgress;
  MiniAppException? get error;
  VoidCallback? get retry;
  VoidCallback get cancel;
}
```

`downloadProgress` ranges from 0 to 1 for a measurable download only.
It is null for an unknown total, other stages and the current whole-package
transport. Fast opens need no extra frame for the splash.

The builder renders changing state. The SDK starts the work. In
`awaitingRetry` it supplies an error and a retry callback while the original
future remains pending. Never retry an artifact that may already have
entered the VM. Final failure removes the placeholder and completes the
future with an error.

Canceling preparation returns `null`. Invoke retry and cancel from UI
callbacks. Stale callbacks have no effect. The default splash supports
back navigation and offers retry when safe.

### 5.3 Moving shared behavior into the SDK

The names below refer to the earlier
[example host](../../examples/mini_app_host/lib/mini_app_mvp_app.dart).

| Previous owner | SDK responsibility | Example responsibility |
| --- | --- | --- |
| `_MiniAppMvpAppState.initState` | Runtime assembly and ownership | Configuration, development keys and smoke isolation |
| `_FlutterDdmRuntime` | Loader calls, error conversion and possible VM entry | Supply runtime settings |
| `_MiniAppGatePageState._load` | Preparation, validation, cancellation, retry, mounting, stale cleanup and default UI | Optional splash visuals |
| `_FlutterMiniAppNavigator` and manual pushes | Bindings, target resolution, route containers, results, permissions and queue | Call public push and pop |
| Gate session disposal | References, retention, lifecycle and final close | No manual session counting |
| Gate presentation | Generic page and startup UI | Demo title, release menu, rollback and theme |
| `_DevelopmentReleaseController`, `_runSmokeCheck`, `_openMountedMiniApp` and `_MountedMiniApp` | Public SDK behavior only | Development controls and smoke checks through real UI |

The SDK coordinates preparation, navigation and results. Components use
the same runtime. Gate internals, navigation implementations, DDM adapters,
session tables, queues and reference counts stay private. The host entry
point exposes installation and configuration. Tests use `mini_app_host.dart`
without private state or smoke-only hooks.

The SDK depends on the Dart protocol and loader. The host no longer needs a
direct loader dependency. The CLI and server share the pure Dart protocol,
so building packages requires no Flutter UI dependency. See the
[framework layout](flutter-ddm-mini-app-framework-design.md#42-package-layout).

The Material allowlist lives in `examples/mini_app_material`. The example
host's dynamic interface uses `package:mini_app_material/mini_app_material.dart`
and the same restricted `show` list. Each host sets its own UI policy.
Reusable infrastructure lives in `pkgs/`. Examples contain app code, UI
exports, configuration and acceptance flows. Root `tool/` holds repository
checks and toolchain setup.

## 6. Embedding components

Providers implement `componentFactory`. Consumers mount `MiniAppComponent`
without managing provider objects, bytes, close calls or references.

```dart
MiniAppComponent({
  Key? key,
  required String appId,
  required String route,
  Object? args,
  WidgetBuilder? loadingBuilder,
  MiniAppComponentErrorBuilder? errorBuilder,
});

typedef MiniAppComponentErrorBuilder = Widget Function(
  BuildContext context,
  MiniAppException error,
  VoidCallback? retry,
);
```

`route` names a component export. The required `appId` keeps its provider
independent of surrounding navigation. On an ordinary Flutter page the host
supplies the consumer scope. A missing `MiniAppHost` is an error.

- Cold preparation shows a local placeholder. It opens no splash route or
  provider home page. The SDK supplies default loading and error UI.
- The loaded widget inherits provider navigation and assets. Loading and
  error builders still run in the consumer's context.
- A consumer session pins the first successfully resolved provider version.
  Later mounts reuse that choice and can share the provider app. Each
  mounted widget has independent state and references. A new consumer
  session can select another release.
- Changing arguments resolves a fresh builder without adding a mount when
  the key, app ID and route stay the same. A new target or key ends the
  earlier mount or request. Ignore stale asynchronous results.
- Retry operates within the current mount. Unmounting invalidates callbacks
  and releases only that mount's reference.
- A page opened from a component retains its own reference, even after its
  source disappears. Nested consumers belong to the calling session.
  Reject cyclic dependencies with `componentDependencyCycle`.

```dart
MiniAppComponent(
  appId: 'shop',
  route: '/product-card',
  args: const {'id': '42'},
);
```

## 7. Errors and external URIs

```dart
enum MiniAppErrorCode {
  invalidArguments,
  invalidRoute,
  navigatorUnavailable,
  sourceDisposed,
  navigationDenied,
  releaseNotFound,
  incompatibleRuntime,
  downloadFailed,
  integrityFailed,
  installFailed,
  bytecodeLoadFailed,
  invalidEntrypoint,
  appInitializationFailed,
  routeNotFound,
  componentNotFound,
  componentDependencyCycle,
  assetNotFound,
  scopeClosed,
  capabilityDenied,
}

final class MiniAppException implements Exception {
  const MiniAppException({
    required this.code,
    required this.message,
    this.cause,
  });

  final MiniAppErrorCode code;
  final String message;
  final Object? cause;

  @override
  String toString() => 'MiniAppException($code): $message';
}
```

Branch on the public code. The diagnostic `cause` has no stable type or
message and should stay out of user-facing UI. The runtime determines retry
safety using factors such as possible VM entry.

Unknown routes, unknown components, invalid arguments, denied access and
disposed sources fail individual requests. Integrity, compatibility, entry
point and initialization failures use the host's release recovery policy.
Complete with an error once recovery is exhausted.

At the host boundary, convert `miniapp://appId/path?query` into `appId`,
`route` and `args`. Reject duplicate query keys. Convert query data into a
read-only `Map<String, String>`. Merge other inputs before pushing, so
only one argument object reaches the destination.

## 8. Acceptance criteria

Exercise the public interfaces with controlled DDM, transport, clock and
storage adapters. Observe UI behavior through the navigator and components.
Private tables and counters are implementation details.

| ID | Area | Expected observation |
| --- | --- | --- |
| M1 | Factory | Load an artifact once. Resume live apps and recreate evicted apps without reloading bytecode. |
| M2 | Scope | Pin versions on resume. Reconsider on new sessions. Reject reads after close. |
| M3 | Preparation | Work offline from cache. Reject invalid or incompatible packages before entry. Keep healthy versions after request errors. |
| M4 | Lifecycle | Launch and close at most once. Component-only use creates no page events. Cleanup survives callback errors. |
| N1 | Results | Cold and warm pushes wait for pop and return the matching value or null. Child returns leave parent results pending. |
| N2 | Splash | Transition preserves the future. Late work cannot reopen a canceled page. Failure and cancellation settle once. |
| N3 | Retry | Keep the original future. Report terminal `MiniAppException` and ignore stale callbacks. |
| N4 | Queue | A cache hit cannot jump ahead. Share preparation without combining results or waiting for pages to close. |
| N5 | Sessions | A → B → A/detail resumes the correct app with a new page. Explicit IDs resolve independently of component sessions. |
| N6 | Back | Return to the caller or host, deny missing targets, protect consumer pages and handle system back. |
| C1 | Loading | Use local UI and provider navigation and scope without creating a page. |
| C2 | Mounts | Independent state can share one app. Removing a mount preserves other consumers. |
| C3 | Changes | Refresh builders without extra references. Ignore stale results after target changes or disposal. |
| C4 | Isolation | Separate consumer and standalone state, pin provider versions and reject cycles. |
| C5 | Page ownership | A page opened from a component retains assets after that component unmounts. |
| H1 | Integration | A minimal host uses the SDK assembly and public navigation without copying the gate or implementing adapters. |
| H2 | Dependencies | Keep demo behavior and private state out of SDK APIs. Preserve an acyclic dependency graph and a pure Dart CLI. |
| I1 | Real DDM | Verify two creators, page results, assets, cross-scope mounts, offline use and old sessions. |

The SDK now uses Flutter widgets and contexts in place of the early
Object-based Dart prototype. Migration checks cover Flutter tests, dynamic
interface visibility and CLI separation. N2 covers the splash transition.
Business-level stack resets remain outside this scope.

## 9. Confirmed design decisions

| Group | Decision | Status |
| --- | --- | --- |
| B1 | New page per push, app reuse without stack reset, explicit IDs target standalone sessions | Migrated in section 4.2 |
| B2 | Return only eligible pages, delegate root returns to the host and deny invalid pops | Migrated in section 4.3 |
| B3 | Scope, events, errors, host installation, splash, components, version pinning, URI validation and acceptance criteria | Migrated in sections 1–8 |

The CLI builds packages and writes the host API version from the shared
protocol. The independent server lives in `pkgs/mini_app_server/`. Uploads,
persistent service storage and production administration remain separate
design topics.
