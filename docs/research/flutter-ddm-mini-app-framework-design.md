# A mini app framework built on Flutter DDM

This design uses Flutter Dart Dynamic Modules (DDM) to download, install,
load, route and update trusted first-party mini apps. The original DDM
experiments have been removed. Their [artifact findings](flutter-ddm-artifacts.md),
[release size measurements](ddm-release-size-comparison.md) and
[runtime research](mini-app-runtime-research.md) remain available. Run the
[example host](../../examples/mini_app_host/README.md) to try the framework.

The 2026-10-28 review confirmed the four-method MiniApp contract, navigation,
component sharing and migration of reusable host code into the SDK. B1, B2
and B3 in the [design record](mini-app-sdk-contract-draft.md) are settled.
Business-level `reLaunch`, implicit resets and rebuilding old stacks remain
out of scope.

See the [SDK guide](../../pkgs/mini_app_sdk/README.md) for the public API and
the [build tool guide](../../pkgs/mini_app_tool/README.md) for the CLI,
automatic host API version and separate server. The Build Kit, UpdateManager,
subpackages and resource extensions below are proposals.

## 1. Responsibilities

DDM adds Dart libraries to a running Flutter app and executes an entry
point. The framework supplies the surrounding services.

1. **Host runtime** manages routes, shared components, packages, DDM loading,
   app creation, session lifecycle and host capabilities.
2. **Build and package protocol** compiles Dart to bytecode and combines it
   with a manifest and assets in a verifiable archive.
3. **Distribution** supplies release metadata and artifacts compatible
   with the client's `runtimeId`.

The initial design assumes internally built and signed code. Each release
has a main bytecode file whose entry returns a `MiniAppFactory`. The host
uses the factory to create one `MiniApp` per new session. Images, JSON and
other resources live alongside bytecode in the package.

Apps compile against a fixed host SDK. To share components, the host
resolves a provider without importing another dynamic app's private code.
A session pins its version. A new release has a unique Dart library URI
prefix and a new creator for future sessions. Existing libraries stay
loaded.

This design supports on-demand first opens, cached returns, navigation,
host calls, background prefetch, upgrades and rollback.

## 2. Assumptions

- `loadModuleFromBytes` loads DDM bytecode. Modules can return objects or
  closures, call host interfaces, construct widgets and maintain
  `StatefulWidget` state.
- Flutter, Dart, platform dill, build settings and the dynamic interface
  must match across host and module.
- Wider interfaces interfere with AOT tree shaking. Exposing all of
  Material significantly increased host size in the experiment.
- The tested DDM toolchain lacks a stable cross-version bytecode ABI,
  complete provenance checks and an unload operation.
- DDM shares the host process and heap. Untrusted code would require a
  genuinely isolated execution model.

## 3. Mapping platform concepts to Flutter

| Concept | Flutter DDM design |
| --- | --- |
| Host and base library | DDM-enabled engine, host AOT and `mini_app_sdk` |
| Package identity and integrity | Signed `manifest.json` and release metadata |
| Creation | Entry returns a `MiniAppFactory` function |
| App | `MiniApp` holds session state and receives lifecycle events |
| Host session | `MiniAppSession` associates the app, release, pages, components and resources |
| Package | Container with bytecode, manifest and assets |
| Page | `MiniPageFactory` supplied by the app and invoked by the host |
| Component | Builder from `MiniApp.componentFactory(route, args: ...)` with host-managed mounts |
| JS API equivalent | Scoped host capabilities |
| Page resolution | `MiniApp.pageFactory(route, args: ...)` validates and resolves each request |
| Subpackages | Initially one complete package. Future work can map routes to additional packages. |
| Lifecycle | Host events sent to the corresponding app, including page events |
| Update model | `latest → pending → current` with a session snapshot |
| Fallback | Keep current when pending fails and retain eligible history |

Dynamic pages join the host's widget tree directly. Platform comparisons
inform delivery, routing and lifetime decisions.

## 4. Architecture

```text
Build
  Host Build Kit ──> MiniApp Compiler ──> signed .fma package
                                              │
                                      Artifact Repository/CDN
                                              │
                                      Release Metadata

Device
  Host Router
      │ resolve(miniapp://appId/path)
      ▼
  MiniApp Manager
      ├── Release Resolver
      ├── Package Manager: download / verify / install / cache
      ├── DDM Runtime Adapter: loadModuleFromBytes
      ├── App Factory Validator & Table
      ├── Session, Component References & Lifecycle Manager
      └── Capability Broker
                  │
                  ▼
       DDM-enabled Flutter Engine
```

### 4.1 Host integration

The original sketch grouped the work behind one manager.

```dart
abstract interface class MiniAppManager {
  Future<ResolvedMiniPage> resolve(MiniAppLocation location);

  Future<void> prefetch(MiniAppId appId);
}
```

In this sketch, `resolve` selects, downloads, verifies, installs and loads
an artifact, checks the creator type, creates the app and resolves the
page with its arguments. The router handles loading, content and errors.
The [SDK contract](mini-app-sdk-contract-draft.md) describes the actual
navigator and component interfaces. Consumers need no `ResolvedMiniPage`
or direct provider access.

`prefetch` stops after installation. Deferring VM loading and creator
validation until an actual page or component request avoids retaining
unused Dart libraries for the rest of the process.

The SDK assembles the catalog, storage, verifier and loader. A typical host
configures `MiniAppManager.http`, installs `MiniAppHost` and uses public
navigation. It can replace specific adapters without reproducing the
example's old gate, navigator or session cleanup logic.

### 4.2 Package layout

As of 2026-11-17 reusable packages live under `pkgs/` and have no dependency
on `examples/`. Examples provide app code, UI exports, integration settings,
release controls and smoke checks. See the
[repository layout](../../README.md#repository-layout).

```text
pkgs/
  mini_app_sdk/
    lib/mini_app_sdk.dart       # App-facing API
    lib/mini_app_host.dart      # Host setup and configuration
    lib/src/                    # Runtime, navigation, splash, components, DDM and I/O
    test/runtime/               # Adapter tests through the public host API
  mini_app_protocol/            # Package, manifest and signature protocol
  mini_app_tool/                # Bytecode compilation, packaging and signing
  mini_app_server/              # Storage, release selection and downloads
  dynamic_modules/              # Loader matching the pinned Dart SDK
tool/
  mini_app.sh                   # CLI wrapper
  test.sh                       # Repository checks
examples/
  mini_app_host/                # SDK configuration and integration
  mini_app_material/            # Shared example UI allowlist
  mini_apps/example_shared/     # App code shared by A and B
  mini_apps/example_a_v1/       # Example A v1 and assets
  mini_apps/example_a_v2/       # Example A v2 and assets
  mini_apps/example_b/          # Example B pages and shared components
```

Hosts import `package:mini_app_sdk/mini_app_host.dart`. The SDK calls the
loader and owns adapter tests. The example and dynamic interface use the
same `package:mini_app_material/mini_app_material.dart` URI. Other hosts
maintain their own UI policy. Only business-facing types belong in the
dynamic interface. Loader internals, file access and management tables
stay private.

The server and CLI use the same protocol. All three are independent of
Flutter UI. Server implementation and tests live in `pkgs/mini_app_server/`.
Example scripts start and call the service. Root `tool/` provides toolchain
setup and repository checks.

### 4.3 One engine and one UI isolate

```text
FlutterEngine
└── Root isolate
    ├── Host AOT library
    ├── mini_app_sdk
    ├── App A v1 DDM libraries
    ├── App B v3 DDM libraries
    └── One Flutter widget tree
```

All apps share the event loop and heap. Heavy synchronous work blocks
the host. Sessions using the same artifact share libraries, whose globals
and static fields can survive until process exit. `MiniAppSession` provides
logical ownership only.

Keep session state in the newly created `MiniApp` and page state in its
widgets. A future isolated runtime would need messaging or a declarative
renderer. The current interface returns live widgets.

## 5. Package format

The proposed Flutter Mini App archive uses the `.fma` extension and ZIP
container. The outer package supplies assets, metadata and integrity checks.

```text
hello-1.2.0.fma
├── manifest.json
├── manifest.sig
├── modules/
│   └── main.bytecode
└── assets/
    ├── images/logo.webp
    └── data/cities.json
```

### 5.1 Example manifest

```json
{
  "schemaVersion": 2,
  "appId": "com.example.weather",
  "version": "1.2.0",
  "buildId": "20260826.3",
  "runtimeId": "sha256:...",
  "hostApiVersion": 2,
  "modules": {
    "main": {
      "file": "modules/main.bytecode",
      "sha256": "...",
      "size": 48321,
      "libraryPrefix": "miniapp/com.example.weather/1.2.0/20260826.3"
    }
  },
  "assets": {
    "images/logo.webp": {"sha256": "...", "size": 12084},
    "data/cities.json": {"sha256": "...", "size": 9801}
  }
}
```

- Release metadata supplies the archive URL, byte count and digest.
- `manifest.sig` signs canonical `manifest.json`. Verify each payload's
  digest and size during installation.
- The signed manifest determines app identity, version, payloads and runtime
  compatibility.
- App factories resolve pages and components. The manifest needs no second
  export map. The four methods contain no default entry.
- Host policy and scoped interfaces enforce capabilities. Removing Config
  leaves authorization in force. Preflight requirements remain separate.
- Include at least app ID, version, runtime ID and package hash in cache keys.

## 6. Building modules

### 6.1 Proposed Host Build Kit

The current builder reads the projects passed through `--host` and
`--module`, resolves packages and generates the host dill and module
bytecode. See [mini_app_tool](../../pkgs/mini_app_tool/README.md).
A future kit could allow independent compilation without the host sources.

```text
host-build-kit/<runtimeId>/
├── host_no_aot.dill
├── dynamic_interface.yaml
├── platform_strong.dill
├── package_config.json
├── build_defines.json
└── toolchain.json
```

A runtime fingerprint should cover the Flutter and engine revisions, Dart
SDK revision, platform dill, `host_no_aot.dill`, dynamic interface, target
model, build mode and Dart defines. `hostApiVersion` describes semantic
compatibility. `runtimeId` identifies the concrete bytecode environment.

### 6.2 Compilation

The builder uses the specified host and pinned toolchain, with each
project's resolved dependencies. The generated compiler arguments follow
this general pattern.

```text
dart2bytecode
  --target flutter
  --platform <platform_strong.dill>
  --import-dill <host.dill>
  --validate <dynamic_interface.yaml>
  --prefix-library-uris <unique app/version/build prefix>
  <module entrypoint.dart>
```

1. Collect bytecode and static assets.
2. Generate the manifest and per-file digests.
3. Sign the manifest with the release key.
4. Build the `.fma` archive.
5. Write local artifacts and a per-version inventory. Upload and activation
   are separate operations.

One business version may need several runtime builds. Build each
`runtimeId` separately until iOS and Android compatibility is demonstrated
on devices. Storage can deduplicate identical content by digest.

## 7. App and shared component contract

The contract evolved in several steps.

| Date | Decision |
| --- | --- |
| 2026-09-08 | Remove `MiniAppDefinition` and expose factories and lifecycle directly on `MiniApp`. No Config wrapper. |
| 2026-09-09 | Use `MiniPageContext` for the owning app's scope and obtain navigation through Flutter's `BuildContext`. |
| 2026-09-10 | Encapsulate cache checks, preparation, startup UI and navigation in one push with optional `appId`. Expose `splashWidgetBuilder` to the host. |
| 2026-09-14 | Return a typed page result, keep retries within one request and bind embedded components to the provider. |
| 2026-09-16 | Consolidate scope, events, host installation, component consumption and errors in the [SDK contract](mini-app-sdk-contract-draft.md). Exclude implicit resets. |

### 7.1 Public interface

```dart
import 'dart:async';
import 'package:flutter/widgets.dart';

// Create the app for one session.
typedef MiniAppFactory = MiniApp Function(MiniAppScope scope);

// Pages and components receive the context of their owning app.
typedef MiniPageFactory = Widget Function(MiniPageContext context);

typedef MiniPageSharedComponentFactory = Widget Function(
  MiniPageContext context,
);

abstract interface class MiniPageContext {
  MiniAppScope get scope;
}

abstract interface class MiniApp {
  MiniPageFactory pageFactory(String route, {Object? args});

  FutureOr<void> onLifecycle(MiniAppLifecycleEvent event);

  FutureOr<void> close();

  MiniPageSharedComponentFactory componentFactory(
    String route, {
    Object? args,
  });
}
```

The optional `Object?` lets pages omit arguments. App code parses and
validates them. Factories return builders. The host mounts each result.
The [SDK contract](mini-app-sdk-contract-draft.md) defines the full scope
and lifecycle fields.

`MiniPageContext.scope` belongs to the provider. It supplies app ID,
version, session ID and assets. The factory already received the route
and arguments. Widgets get their Flutter `BuildContext` through Flutter's
own build methods.

Pages and components use separate namespaces. For example, `/detail` can
name a page and `/product-card` a public component.
`MiniPageSharedComponentFactory` builds a component. Invoking it creates
no page or general access to private provider routes.

### 7.2 Creating an app

The parameterless DDM entry returns `Object?` containing a creator.
A top-level function avoids capturing the state or scope of one session.

```dart
@pragma('dyn-module:entry-point')
Object? dynamicModuleEntrypoint() => createApp;

MiniApp createApp(MiniAppScope scope) => ShopApp(scope);
```

The host validates and caches the creator.

```dart
final result = await ddmRuntime.load(bytes);
if (result is! MiniAppFactory) {
  throw const InvalidMiniAppEntrypoint();
}

// Cache the creator by immutable artifact identity for this process.
final createApp = result;

// Create an app only for a new session. Warm navigation reuses it.
final app = createApp(scope);
```

One artifact loads once per process. After an app closes, the creator
makes a fresh object for the next session. A warm start uses the existing
app. The host creates the scope from verified app ID, version, package hash,
session and authorized resource access. Installation handles stay private.
Apps only receive controlled interfaces.

### 7.3 Routes, arguments and builders

```dart
final pageBuilder = app.pageFactory(
  '/detail',
  args: const {'id': '42'},
);
final page = pageBuilder(pageContext);

final componentBuilder = providerApp.componentFactory(
  '/product-card',
  args: const {'id': '42'},
);
final component = componentBuilder(componentContext);
```

The snippet illustrates factory calls. Host wrappers mount the results
and manage sessions, versions and references.

- Factories choose exports, validate arguments and return builders that
  capture those arguments.
- Flutter can run a builder repeatedly. Keep startup, networking and
  reference counting outside it.
- External query data can become a string map. Internal callers can agree
  on immutable data or shared SDK types. Avoid provider-private types.
- `Object?` guarantees neither serialization nor immutability. Keep values
  stable throughout asynchronous preparation. Resolve a fresh builder
  when component arguments change.
- Report unknown pages, unknown components and invalid arguments as
  `routeNotFound`, `componentNotFound` and `invalidArguments`. These request
  failures leave the release available. See
  [SDK errors](mini-app-sdk-contract-draft.md#7-errors-and-external-uris).

### 7.4 Where configuration responsibilities moved

| Responsibility | Owner |
| --- | --- |
| Route validation | Host checks syntax. App factories resolve exports without global `registerPage` or a second route table. |
| Default entry | Callers specify a route. `/` works only when the app implements it. |
| Capabilities | Host policy and scoped interfaces authorize use. A future preflight check would need separate negotiation or metadata. |
| Package identity | Signed package and release metadata determine identity, version, integrity and runtime compatibility. |
| Subpackage lookup | One main module initially. Resolving arbitrary paths before loading requires a future protocol. |

See [decision B3](mini-app-sdk-contract-draft.md#9-confirmed-design-decisions).

### 7.5 Ownership of shared components

Because `componentFactory` is an instance method, component-only use
requires a provider app with its own state, scope and lifecycle. It can
run without opening a page. Each widget mounts independently.

The host owns the following steps.

1. Resolve the provider and release, prepare the package and creator and
   obtain the app. The runtime handles asynchronous preparation.
2. Acquire a resource reference before resolving the builder. Keep it
   across rebuilds. Count each mount once and release on cancellation,
   failure or unmount.
3. Bind scope and navigation to the provider's session and pinned assets.
   Flutter tree placement alone cannot determine identity or permissions.
4. Track visibility. End a provider only after its pages, components and
   pending work have released their references and the host chooses to
   evict it.
5. Ensure updates and reopenings never capture stale arguments, closed
   apps or assets from the wrong release.

Within one consumer session and immutable provider release, multiple
components can share the provider app. Keep distinct consumers and the
standalone provider independent. The runtime tracks app lifecycle while
components use ordinary widget mount, update and unmount events. It emits
no artificial `pageLoad` or `pageUnload`. For pinning, cycles and visibility,
see [embedding components](mini-app-sdk-contract-draft.md#6-embedding-components).

### 7.6 Context-bound navigation

A widget or callback uses its own Flutter `BuildContext`.

```dart
// Use the session bound to this navigator.
MiniAppNavigator.of(context).push(
  '/detail',
  args: const {'id': '42'},
);

// Select an explicit destination app.
MiniAppNavigator.of(context).push(
  '/detail',
  appId: 'com.example.shop',
  args: const {'id': '42'},
);

MiniAppNavigator.of(context).pop();
```

The SDK provides `MiniAppNavigator.of(context)`. Implementing `MiniApp`
requires no navigator getter or custom controller. One positional
`String route` and optional named `String? appId` and `Object? args` cover
both local and explicit navigation.

- With a null ID, resolve in the bound app session and keep its version.
- An explicit ID selects the target app. The SDK checks permissions,
  prepares packages and resolves a standalone session. A matching ID
  alone forces neither a download nor creation.
- An unbound host must supply an ID. Empty IDs are invalid.
- The nearest SDK binding identifies the source, pinned release and
  presentation location. The host router owns the underlying stack.

The application only requests navigation. The SDK coordinates with package
and runtime services and decides whether to show startup UI.

For an A component mounted inside B, the component's binding belongs to A.
The surrounding B page still uses B.

```dart
// This context is below the wrapper for an A component mounted in B.
final navigator = MiniAppNavigator.of(context);

// Use the pinned A session by default.
navigator.push('/detail');

// Select B explicitly.
navigator.push('/detail', appId: 'B');
```

The local binding changes neither the host stack owner nor the permissions
of the source. A component cannot directly pop B's page. See
[decisions B1 and B2](mini-app-sdk-contract-draft.md#9-confirmed-design-decisions).

Use a context below the wrapper. Missing bindings produce explicit errors.
A saved handle expires when its source unmounts. Check validity on each
operation and again after asynchronous work. A canceled request must never
open late. Lifecycle callbacks without a UI context would require an
explicit navigation design of their own.

### 7.7 Push and pop results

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

Following [Flutter Navigator.push](https://api.flutter.dev/flutter/widgets/Navigator/push.html), the returned `Future<T?>` belongs to the destination page.
There is no public task object with separate opening and closing futures.

| Event | Result |
| --- | --- |
| Download, app creation, stack commit or first frame | Keep waiting. Track release health separately. |
| Destination pop | Complete with the matching typed result or null. A child pop leaves the parent future pending. |
| Back during splash | Cancel and return null. Ignore late preparation. |
| Unrecoverable preparation failure | Complete with an error from download, verification, loading, app creation or page resolution. |
| In-place retry | Keep the original future pending. A fresh open after terminal failure creates a new request. |

Resolve exactly once, including cancellation races. Errors during normal
business execution fall outside preparation. Cross-app pushes use the same
page result. Returning from a page need not close the app. Host removals
and splash transitions must also settle the correct results.

## 8. SDK and host capabilities

### 8.1 Limit the Material surface

The size experiment showed the AOT cost of exporting all of Material.
A narrow facade can expose a selected set of types. This sketch omits
some entries.

```dart
// mini_app_ui.dart
export 'package:flutter/material.dart'
    show
        BuildContext,
        Widget,
        StatelessWidget,
        StatefulWidget,
        State,
        Text,
        Column,
        Row,
        ...;
```

A generator could maintain the dynamic interface from approved types.
This is easier to maintain than individual YAML members and approached
the precise member allowlist in the size experiment.

### 8.2 Mediate device access

Keep direct `dart:io`, MethodChannel, plugin instances and arbitrary paths
out of app code. Scope assets to the owning app and resolve navigation
through its binding.

```dart
pageContext.scope.assets.bytes('images/logo.webp');
MiniAppNavigator.of(buildContext).push('/detail');
```

The host binds each capability to a caller. The proposed HTTP and storage
interfaces would need to enforce domain policy, authorization, app
namespaces and quotas. Assets should remain within installed files.
Navigation exposes only eligible operations. Native plugins are statically
integrated in the host behind narrow interfaces.

The dynamic interface controls compile-time visibility. A narrow type list
can still expose privileged objects indirectly. The host must retain
runtime authorization.

## 9. Routing and on-demand preparation

External links have this form.

```text
miniapp://<appId>/<path>?<query>
```

For example, this link targets a weather detail page.

```text
miniapp://com.example.weather/pages/detail?city=shanghai
```

The host converts app ID, path and query into a navigation request. Convert
the query into a string map and reject repeated keys. Ordinary navigation
uses structured arguments. See
[external URIs](mini-app-sdk-contract-draft.md#7-errors-and-external-uris).

### 9.1 Opening a page

The 2026-09-10 design placed the following steps behind `MiniAppNavigator`.
The prototype's mandatory `MiniAppGatePage` was removed from the contract.

1. Bind the request to its source. Use the bound session or resolve the
   explicit app. Select a release and runtime artifact only for a new run.
2. If the app is ready, open the page directly. Otherwise use a splash
   while preparing it. A disk hit can still require verification, loading
   and initialization.
3. For missing packages, download the complete archive, check size, hash,
   manifest signature and payload hashes, then commit `.fma` atomically.
   Recheck cached packages without downloading. The initial design keeps
   the archive intact without a separate disk resource tree or index.
4. Load `main.bytecode` through the DDM adapter once per artifact. Validate
   and reuse its `MiniAppFactory`.
5. For a new session, call `createApp(scope)`. Associate app, pinned
   release and scope in `MiniAppSession`.
6. Resolve `app.pageFactory(path, args: ...)` and mount the result through
   a wrapper that owns navigation and resource references.
7. Commit the destination directly or replace the startup UI. Leave no
   splash entry beneath it. Startup UI emits no business page events.

The navigator cleans up failure and cancellation. Recheck request and
source validity after asynchronous preparation.

### 9.2 Installed, loaded and running

An installed archive saves transfer and installation time. It still needs
a validated creator. A loaded artifact provides that creator for a new
app. A live session already has an app. The fast path can proceed without
a splash.

Share preparation for matching artifacts. Canceling a request releases
only its own references. A shared download may continue as prefetch.
Background prefetch stops at `installed` to avoid retaining unused
libraries in the process.

### 9.3 Route ownership

The host router binds each destination to app ID, version and path. The
module is initially `main`. Apps use `MiniAppNavigator` for local push and
pop, cross-app opening and returning to the host. Preparing a provider
and calling `componentFactory` adds no page. Replace, `reLaunch` and
implicit resets are outside this design.

### 9.4 Custom startup UI

The host supplies `splashWidgetBuilder`, previously discussed as
`launchPageBuilder`. It must be available before the target package loads.
Its only job is to build UI. The SDK manages timing, downloads, retry,
cancellation and navigation. See
[host installation and splash state](mini-app-sdk-contract-draft.md#5-host-integration-and-splash-ui).

### 9.5 Preserving the page result

Flutter completes the replaced route's future during a replacement. The
SDK therefore keeps a separate association between the original request
and the destination. Replacing a splash or changing its content must
preserve that association. See [Flutter NavigatorState.pushReplacement](https://api.flutter.dev/flutter/widgets/NavigatorState/pushReplacement.html).

Advance the queue after preparation and commit, failure or cancellation.
Waiting for the public page result would prevent a second navigation while
the first page is open. Requests can share preparation and still have
independent results. On termination, release references and ignore late
callbacks. Retry keeps the request alive. See
[ordering and cancellation](mini-app-sdk-contract-draft.md#44-ordering-and-cancellation).

## 10. Installation and loading state

```text
Package state
absent → resolving → downloading → verifying → installing → installed

Process state
notLoaded → loading → loaded → activeSessions(n) → idle
                  └→ rejected
```

Deleting an installed archive leaves any loaded libraries in memory.
An archive on disk alone supplies no callable page factory. Track three
distinct concepts even when there is no separate persistent index.

```text
InstalledPackageIndex   # Verified packages present on disk
LoadedModuleTable       # Creators and minimal artifact metadata in this process
ActiveSessionTable      # Apps, pinned versions, pages, component references and scopes
```

Key the loaded table and shared loading work by at least runtime ID, app
ID, version, build ID and package hash. A version number alone cannot
distinguish rebuilds or incompatible host runtimes. A single `isLoaded`
flag cannot represent update, fallback and concurrent request states.

### 10.1 Logical teardown

Once the host chooses to end a session and all relevant UI operations have
completed or been canceled, orderly teardown follows this sequence.

1. Deliver `pageUnload` for removed pages, unbind components, emit
   `appHide` as needed and send `appClose` once.
2. Invoke `MiniApp.close()`.
3. Remove builders and mount records and release the session's app reference.
4. Close capabilities, network operations, storage handles and subscriptions.
5. Release widgets, scope and resources. Reclaim decoded data and raw
   buffers only when no other consumer holds them.
6. Retain verified packages on disk for reuse.

Hidden mounts still hold references. A transient change during replacement
cannot determine session termination. An app can have no pages while
components or preparation work remain active. Once references reach zero,
the host can keep an idle app for warm resumption within its own budget.
See [SDK lifecycle](mini-app-sdk-contract-draft.md#3-lifecycle).

The process retains a minimal creator and artifact identity. Drop closed
apps, scopes and captured builders. The current DDM runtime cannot unload
libraries, metadata or statics before process exit. References kept by
application code also remain outside the host's control.

The SDK caches the complete `.fma` and extracts bytes during preparation.
An expanded installation tree and lazy disk reads remain possible
optimizations.

## 11. Updates and rollback

The SDK implements version pinning, health-based promotion, offline caching
and failure recovery. A public UpdateManager, persisted pending state and
explicit `applyUpdate` restart are future work. Updates cause no implicit
page reset.

The proposed release resolver would manage four states.

```text
latestRelease   # Most recent release for which this device is eligible
pendingRelease  # Downloaded, verified and ready to apply
currentRelease  # Last healthy local default
sessionRelease  # Immutable snapshot for one running session
```

Fallback history and quarantined releases remain internal. The demo's
Publish and Rollback controls exist for testing.

- A difference between latest and current corresponds to
  `onCheckForUpdate(hasUpdate: true)`.
- Successful download, verification and installation produce pending and
  `onUpdateReady`.
- A cold start or explicit restart can apply pending.
- Download or verification failure produces `onUpdateFailed` and preserves
  current.
- Each running session continues to use its own snapshot.

### 11.1 Unique library URIs

```text
miniapp/<appId>/<version>/<buildId>/...
```

The builder and manifest use this prefix. Runtime ID participates separately
in compatibility and cache identity. Load each artifact once per process.
A new version adds uniquely named libraries. Future sessions call that
version's `MiniAppFactory`.

### 11.2 Session snapshots

A session keeps its release from creation to final teardown. Background
updates can prepare packages without altering live apps. Pages and local
navigation retain the same app and version. A future explicit update must
create a new session.

Mounted components likewise retain their provider version. Another
session's update cannot replace them. Updating a live consumer would
require a policy that preserves the relationship between provider types,
existing UI and business state.

### 11.3 Recovery sequence

1. Prepare the latest release as pending in the background. Stop before
   VM entry.
2. Try pending on the next cold start or requested restart.
3. Quarantine a candidate for an attributable, recoverable failure in entry
   validation, creation, initialization or initial UI health. Unknown routes,
   unknown components and invalid arguments affect only the request.
4. Retry with current during the same open. If it is corrupt, try eligible
   fallback history.
5. On success, atomically promote pending, clear that slot and retain the
   previous current in history.
6. A server rollback can select an earlier valid release as latest. Clients
   follow the same promotion sequence.

A component-only session must reach its first visible frame. A page must
also complete `pageReady`. A download or creator alone cannot establish
health. VM or process crashes can require recovery from persisted state
on restart. Loaded versions accumulate code and metadata. A process-wide
version budget remains an open optimization.

## 12. Lifecycle

The host converts Flutter and router events into app and page events.
See [the lifecycle contract](mini-app-sdk-contract-draft.md#3-lifecycle)
for fields, page IDs and shutdown order.

| Event | Trigger |
| --- | --- |
| `appLaunch` | Once after creation. Await before resolving the first page or component. |
| `appShow` | First visible page or component, including resumption in the foreground |
| `appHide` | Last visible UI disappears or the host backgrounds |
| `pageLoad` | After argument resolution and before the first build |
| `pageShow` | Route becomes the visible top page |
| `pageReady` | Post-frame callback after the first render |
| `pageHide` | Another route covers the page or the host backgrounds |
| `pageUnload` | Route disposal |
| `appClose` | Once after references and pending work end, before `MiniApp.close()` |

Events carry `type`, `pageId`, `route` and `args` as applicable. App identity
comes from scope. Diagnostics may include app ID, version, session ID and
mount identity. Components follow widget events and contribute to provider
visibility without generating page events. Serialize callbacks per session.
Call `close()` at most once and finish host cleanup even if a callback fails.

## 13. Dynamic assets

Downloaded resources live outside Flutter's compiled `rootBundle`. Use the
host asset interface.

```dart
pageContext.scope.assets.bytes('images/logo.webp');
```

The builder writes declared resources to `assets/<logical-name>` in the
archive. The SDK verifies them and provides read-only bytes. Closing a
scope invalidates future reads and releases framework references.
Components use their provider's scope independently of tree location.

`MiniAppImage.asset`, an AssetBundle adapter, expanded resource directories
and font loading are possible future extensions.

## 14. Main package and subpackages

### 14.1 One bytecode file per app release

The initial design compiles shared app code once. Both factories resolve
from the loaded main module. There is no within-app code dependency graph
to resolve, and updates and rollbacks operate on a single unit. The host
still prepares cross-app providers separately. A first visit to any page
requires the full module download.

### 14.2 Possible deferred route modules

If measurements justify splitting code, define how to locate a module for
a page or component before downloading it. The four-method protocol of
2026-09-08 has no such index. The removed `MiniAppConfig.routes` and
synchronous factories cannot supply asynchronous lookup.

Options include asynchronous resolution in the main package or distribution
metadata in a signed release snapshot. Keep UI implementations and lifecycle
in app code. Each deferred module would need to meet these constraints.

- Use a unique library URI prefix.
- Depend on the host SDK without importing another dynamic module directly.
- Bring its own business dependencies.
- Supply only assigned pages or components through a future module interface.

All modules within one running app share that app. The main entry owns the
`MiniAppFactory`. Loading a subpackage creates no second app. Consuming a
component from another app is a different relationship.

Independent modules avoid some ordering issues. Sharing substantial Dart
code can still create duplication and compilation constraints. Consider
splitting large images or data by page group before splitting bytecode.

## 15. Errors and observability

The design proposed stable error codes to keep low-level exceptions out
of the router API.

```text
releaseNotFound
incompatibleRuntime
downloadFailed
integrityFailed
installFailed
bytecodeLoadFailed
invalidEntrypoint
appInitializationFailed
routeNotFound
componentNotFound
invalidArguments
capabilityDenied
```

The corresponding event sequence covers the following stages.

```text
route.request
release.resolved
package.cacheHit
download.start/end
verify.start/end
install.end
ddm.load.start/end
app.create.end
page.firstFrame
component.request
component.mount/unmount
app.close
```

Include app ID, version, runtime ID, package hash, path and cache status.
For components, also record provider and consumer sessions and mount ID.
Distinguish safe retry before VM entry from failures where a library may
already be present with an invalid creator. The latter may require another
version or a process restart. Ordinary request errors never justify
reloading the same bytecode.

## 16. Testing through public interfaces

The [acceptance criteria](mini-app-sdk-contract-draft.md#8-acceptance-criteria)
and this section describe observable requirements. Use the manager with
replaceable HTTP or memory catalogs and transports, file or temporary
stores and real or fake DDM adapters. Unit tests can provide a known
`MiniAppFactory`. A smaller integration suite exercises the real engine.
The CLI and server test the shared protocol through their public interfaces.

| Area | Expected coverage |
| --- | --- |
| Concurrency | Concurrent requests for one valid artifact share a download and load. |
| Offline | A cached package remains usable without a network. |
| Verification | Reject signature, hash and runtime mismatches before DDM. |
| Entry and creation | Invalid entry types produce no usable creator. Failed creation or initialization produces no active session. |
| Versions | Preserve earlier sessions after an update. New sessions can use the new version or return to a stable version after rollback. |
| App identity | Load each artifact once. New apps from one creator keep separate state. Resumption and internal navigation reuse the app. Reopening after close reuses only the creator. |
| Arguments | Deliver the current arguments. Refresh captured builders without adding a mount reference. |
| Request failures | Leave release selection, loaded code and other consumers intact after unknown exports or bad arguments. |
| Component-only use | Create a provider app without opening its home page or generating page events. |
| References | Count each mount separately. Release canceled or failed work. Keep the provider alive for remaining mounts and preparation. |
| Assets | Use the pinned provider's assets across updates to the consumer or another provider session. |
| Bindings | Find the closest binding through Flutter context. Avoid a mutable global app and `MiniPageContext.navigator`. |
| A inside B | Resolve matching names in A by default. Explicit B opens B without changing the binding. If only B has the name, an implicit request fails with `routeNotFound`. |
| Source disposal | Reject missing or expired bindings. Cancel pending requests if their source leaves. |
| Lifecycle | Serialize callbacks, close at most once and release host references on errors. |
| Memory | Measure growth across successive loaded versions. |

### 16.1 Navigation results

- On cold and cached opens, keep the result pending after display. Return
  the typed result or null on pop.
- Returning from the splash yields null. Ignore late work and settle once.
- A final preparation failure completes with an error. Retry in place
  preserves the original future through eventual page return.
- Splash replacement alone cannot settle the result. Resolve races among
  failure, cancellation and return once.
- Allow a second push while the first page remains open. Returning from
  the second leaves the first pending.
- Separate cancellation, results and references for requests sharing work.

### 16.2 SDK integration

A minimal host can install the SDK and open a page using public navigation.
The SDK provides catalog, cache, package manager and loader assembly.
Hosts supply configuration and any necessary adapter overrides.

Shared code must stay independent of demo app IDs, publish controls, smoke
callbacks and private widget state. Preserve an acyclic graph and pure Dart
protocol and CLI usage. See H1 and H2 in the
[SDK criteria](mini-app-sdk-contract-draft.md#8-acceptance-criteria).

## 17. Original end-to-end MVP

1. Create Example A (`example_a`) with dynamic `/home` and `/detail` pages.
2. Build an `.fma` with bytecode, manifest, signature and an image.
3. Serve release metadata and the package from local HTTP.
4. Open `MiniAppNavigator.of(context).push('/home', appId: 'example_a')`
   and display the downloaded app.
5. Exercise `/home → /detail → back` through the host router.
6. Restart the process offline and reopen from disk.
7. Publish v2, preserve a v1 session and open v2 in a new session.
8. Roll the release pointer back to v1 and open v1 in a new session.

## 18. Original prototype questions

1. Can two versions with different `--prefix-library-uris` values preserve
   independent stateful widgets in one process?
2. What is the resident memory cost of successive versions?
3. Can another uniquely prefixed module load after an entry failure?
4. Do iOS and Android builds produce identical bytecode for the same
   business code? Preserve separate artifacts if they differ.
5. Do images, JSON and fonts stay version-specific across live sessions?
6. How can Android DDM integration reach the automation level of the iOS demo?
7. Do download savings from independent modules justify duplicated dependencies?

## 19. Migration scope

The SDK migration settled B1, B2 and B3. The CLI retained `build` and
removed `list` and `serve`. Server entry points, implementation and tests
moved to `pkgs/mini_app_server/`. The CLI derives the host API version from
`pkgs/mini_app_protocol/`, which defines shared package and release metadata.

Build and server checks use public interfaces alongside manager, navigator,
component and online/offline DDM coverage. Uploads, production administration,
the Build Kit, proactive updates and complex subpackages remain separate
projects. Stable package and SDK interfaces allow internal adapters for
downloads, CDN, eviction and loading to evolve.

## 20. MVP implementation status

The repository records an iOS Simulator implementation of the end-to-end
flow in section 17. See the [host guide](../../examples/mini_app_host/README.md)
for prerequisites and run the suite from the repository root.

```bash
./examples/mini_app_host/tool/test_mini_app_mvp.sh
```

- `mini_app_protocol` implements canonical manifests, per-payload SHA-256,
  development signatures, ZIP archive construction and bounded extraction.
- `mini_app_sdk` supplies the app creator, four methods, factories with
  arguments, scoped context, navigation, page results and splash UI.
  Internal services handle HTTP, atomic caching, shared work, resources
  and lifecycle.
- A candidate must pass verification, loading, initialization and first
  visible frame checks before promotion. Pages also require `pageReady`.
  Existing apps retain their pinned releases.
- Example A v1 and v2 use unique URI prefixes. Each compiles shared page
  sources into its own bytecode.
- The loopback `mini_app_server` serves packages and supports activation
  and rollback. Release selections live in server memory.
- The Flutter host provides configuration, example UI and smoke orchestration.
  It uses SDK navigation and component mounting.
- The build reads `--host`, repeated `--module` options and
  `flutter_mini_app` in each pubspec, then runs `pub get`. The SHA-256
  runtime fingerprint includes engine, Dart, platform and host dill, dynamic
  interface, compiler and compilation settings. A build selects no release.
- The example exposes the app SDK entry, Dart core libraries and selected
  Material exports from `package:mini_app_material/mini_app_material.dart`.
  The host maintains the dynamic interface.

The server split preserved the HTTP contract and development controls.
`MiniAppModuleManifest` still describes a code module artifact.

Earlier simulator runs downloaded and mounted v1 over HTTP, pushed detail
from home and returned. After loading v2 in the same process, the older
session could still navigate. Rollback restored v1 for a new session.
After stopping the server and restarting the host, the release and archive
were recovered from disk and navigation still worked. The suite also
checked that Example A bytecode and archives were absent from Runner.app.

Both page and component factories return Flutter widgets.
`DevHmacManifestSigner` implements the separate build-side `ManifestSigner`
and host-side `ManifestVerifier` interfaces for development. Production
asymmetric verification remains future work.
