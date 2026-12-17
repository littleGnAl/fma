# Flutter MiniApp architecture

A Flutter host can open pages and embed components from independently
published mini-apps. Each mini-app supplies builders for the host's widget
tree. The host owns the Navigator, the package cache and the Dart runtime.

The [example host](../examples/mini_app_host/README.md) illustrates the
distinction between a page and a component. Example A opens Example B's
color picker as a page and embeds B's counter in its own home page. Both
use B's code, but the picker and the embedded counter can belong to different
sessions.

## Building and publishing

The [build tool](../pkgs/mini_app_tool/README.md) compiles each module against
the host kernel and validates its use of host APIs against the dynamic
interface. The example exposes a [subset of Material](../examples/mini_app_material/README.md)
so the host can omit unused Flutter APIs from its compiled app.

Each mini-app build produces a signed [`.fma` archive](../pkgs/mini_app_protocol/README.md#archive-layout).
Its manifest ties the bytecode and assets to an app ID, version, build ID and `runtimeId`.
The runtime ID fingerprints the [toolchain](toolchain.md), host kernel,
interface, host package configuration, build mode and host API version.
The compiler prefixes library URIs with `miniapp/<appId>/<version>/<buildId>`
so different builds can coexist in the VM.

The build also writes a catalog of available versions for each mini-app.
The [development server](../pkgs/mini_app_server/README.md) imports those
catalogs and serves a release only after an explicit selection. Publishing
and rolling back both select an existing version. A running session keeps
its version so its code, assets and state stay consistent.

## Opening a page

For a host call such as `push('/home', appId: 'example_a')`, the
[SDK](../pkgs/mini_app_sdk/README.md) first looks for a live session for
that app in the calling `MiniAppHost`. A live session goes straight to page
creation. On a cold start, the route displays a splash during preparation.

1. **Resolve the release.** The HTTP catalog reads `releases/<appId>.json`
   and checks the app ID and runtime ID. It resolves relative package URLs
   against the release document's URL.
2. **Prepare the package.** The SDK reads the cached archive or downloads
   it. Both paths check the archive size and hash, signed manifest, host API,
   release identity and payloads. A corrupt cache entry fails preparation
   without a second download. The SDK installs verified downloads atomically.
3. **Load the code.** The SDK requires one module named `main`. Its DDM
   entry point returns a `MiniAppFactory`. The SDK shares the load result
   for the same artifact and DDM runtime, including across sessions.
4. **Start the session.** The factory creates a `MiniApp` with a new
   `MiniAppScope`. The SDK waits for `appLaunch` before asking the App for
   a page or component.
5. **Create the page.** The App's `pageFactory` selects a builder and
   validates the arguments. After `pageLoad` completes, the page takes
   the splash's place on the same route. The caller's future stays pending
   until the page closes.

`MiniAppManager.prefetch` stops after package preparation. Concurrent
requests with the same release identity, hash and size share that work.
Cancelling one request leaves the others running.

## Sessions and navigation

The SDK caches the verified archive on disk and shares the loaded factory
in memory. Each session gets its own App instance and state.
`MiniAppNavigator.of(context)` binds navigation to the nearest host, page
or component. The caller determines which session handles a request.

| Caller | Request | Session |
| --- | --- | --- |
| Host UI | `push('/home', appId: 'example_a')` | A's navigation session in this host |
| [A's home page](../examples/mini_apps/example_shared/lib/example_a.dart) | `push('/detail')` | The calling A session |
| A's home page | `push('/home', appId: 'example_b')` | B's navigation session in this host |
| [B's counter](../examples/mini_apps/example_shared/lib/example_b.dart) embedded in A | `push('/detail')` | B's provider session scoped to A |

An explicit `appId` always selects a host navigation session. Each successful
push creates a separate page, even for the same route. The host processes
requests in order and advances the queue when a page opens, fails or is
cancelled. It does not wait for that page to pop. In a stack of A → B → A,
the second A page can share the first A page's App state. Popping it returns
to B and completes only that push.

An App can pop the current page only if it belongs to the same session.
Host UI can pop any current mini-app page that the Navigator can pop.
A cross-app component cannot dismiss its consumer's page.

## Shared components

`MiniAppComponent` prepares the provider in place. Loading and error UI
belong to the consumer. The mounted component uses the provider's assets
and navigation. A component from the calling App reuses its session.
The SDK rejects cycles between different provider apps.

Within a consumer session, mounts of the same provider share its App but
keep independent widget state. The consumer pins the provider release until
the consumer ends, even if the provider goes idle and must be recreated.
A page opened by the provider keeps its own session reference, so it
survives removal of the component that opened it.

## Lifecycle and cleanup

The SDK serializes `onLifecycle` calls within each session. Page events
carry a page ID, route and arguments. Two pages at the same route have
distinct IDs.

| Event | Trigger |
| --- | --- |
| `appLaunch` | The factory has created the App. Initialization must complete before use. |
| `appShow` / `appHide` | The first page or component becomes visible or the last one becomes hidden, taking host foreground state into account. |
| `pageLoad` | The page factory returned a builder, before the first build. |
| `pageShow` / `pageHide` | The route gains or loses foreground visibility. |
| `pageReady` | The first visible post-frame callback, once per page. |
| `pageUnload` | A loaded page is released, including cancellation after load. |
| `appClose` | An initialized session ends, immediately before `MiniApp.close()`. |

Components contribute to App visibility without generating page events.
Hidden pages and mounted components retain their references. After the last
reference is released, the manager keeps the session for `idleTimeout`
(five minutes by default). Reuse cancels the timer.

Cleanup invalidates the scope even if an App callback throws. Closing a
session frees the SDK's references to assets but cannot revoke bytes the App
has retained. Loaded Dart libraries stay in the VM. Keep session state on
the App instance so a new session starts with its own state.

## Updates and offline recovery

Server publication and local health are independent. The SDK records a
release as healthy after a page completes `pageReady` or a component reaches
its first visible frame. Prefetching a version leaves the healthy record
untouched.

With `MiniAppManager.http`, recovery depends on where the failure occurs.

| Failure | Behavior |
| --- | --- |
| Release lookup fails with an I/O error or timeout | Use the healthy record for this app and runtime if available. Offline startup also requires its cached archive. |
| The server returns 404, invalid metadata or a different runtime | Report the lookup error to the caller. |
| Download, verification, code loading or App initialization fails | An unpinned session can try a different healthy release for the same app and runtime, unless that release is quarantined. |
| A page or component route or its arguments are invalid | Fail that request without switching the session's release. |

During startup, the manager quarantines packages that fail integrity or
compatibility checks, return an invalid entry point or fail App initialization.
It skips those packages for the rest of the manager's lifetime. A failed
bytecode load can be retried only when the loader guarantees it did not
enter the VM.
See [publishing and rollback](../examples/mini_app_host/README.md#publish-and-roll-back)
to exercise version selection and offline startup.

## Trust boundary

DDM modules run in the host's Dart isolate and share its privileges.
The dynamic interface controls which host APIs the compiler exposes.
Package verification checks authenticity and compatibility. Neither
mechanism isolates untrusted code. Load only trusted first-party modules.
The example uses a shared HMAC key for local development. A production
host should verify signatures without holding the private signing key.
