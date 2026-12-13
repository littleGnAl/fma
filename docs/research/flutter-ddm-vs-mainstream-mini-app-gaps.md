# Comparing the Flutter DDM MVP with established mini app platforms

Research date 2026-09-02. This comparison covers the working prototype of
that date and the public WeChat, Alipay, Douyin, Baidu and Quick App models.
It takes dynamic bytecode loading as given and treats route declaration
syntax separately.

As of 2026-10-28 this is a historical snapshot. The gaps below describe
the early MVP. Paths under `ddm_demo/` and the original class names are
historical references. For current behavior see the
[SDK guide](../../pkgs/mini_app_sdk/README.md),
[tool guide](../../pkgs/mini_app_tool/README.md) and
[repository overview](../../README.md).

## What the prototype established

```text
Release metadata
  → Download a complete .fma
  → Verify archive digest, manifest signature and payloads
  → Commit to cache atomically
  → Load with DDM
  → Register page implementations
  → Mount Flutter widgets
  → Pin a release for the session
  → Upgrade or roll back on a new session
```

The [host example](../../examples/mini_app_host/README.md) and
[smoke script](../../examples/mini_app_host/tool/test_mini_app_mvp.sh)
provide the current verification path.

At the time, the largest gaps concerned a stable runtime contract, trust
and fault isolation, and the platform services behind review, release,
monitoring and distribution. DDM renders Flutter widgets directly in the
host's UI isolate, heap and widget tree. This makes the approach suitable
for trusted first-party features. It provides no third-party sandbox.

## Comparison at the time of the study

| Area | Historical MVP | Platform precedent | Design priority |
| --- | --- | --- | --- |
| Artifacts | One signed ZIP with `main.bytecode` and assets per `runtimeId` | Separate runtime and app releases | Define compatibility and multi-runtime selection early |
| Download | Whole file in memory | Subpackages, prefetch, reuse and sometimes deltas | Define snapshots early and measure demand for splitting |
| Updates | Atomic writes, offline fallback, promotion and session pinning | Cold-start checks, staged release, minimum versions and rollback | Automate selection and recovery |
| Rendering | Widgets in the root isolate | Logic and view layers with a bridge | Decide who can publish before extending the SDK |
| Lifecycle | Flutter widget events and push/pop | App, page and component events | Specify host events, stack behavior and references |
| Capabilities | Navigator and read-only assets | Controlled APIs and permissions | Design authorization before adding APIs |
| Trust | Hashes, ZIP limits, runtime checks and a development HMAC key | Managed upload, review, verification and grants | Plan asymmetric signing, replay protection and auditing |
| Storage | Synchronous in-memory assets | Separate code, resources and user data | Define ownership, quotas and cleanup |
| Isolation | Shared event loop and heap, retained libraries | Controlled execution contexts | Revisit architecture for untrusted code |
| Tooling | Local repository, build scripts, tests and simulator smoke | IDE, CI, test releases, review, access control and rollback | Prioritize trusted builds and audit records |
| Performance | Size experiments and full extraction | Prefetch, streaming, warmup and selective injection | Measure stages before optimizing |
| Observability | Smoke markers and error strings | Startup, page and production error metrics | Establish events early |
| Coverage | One pinned toolchain on the iOS Simulator | Multiple host and OS versions | Model compatible releases before expanding device support |

## 1. Artifacts, subpackages and downloads

In `ddm_demo/packages/mini_app_protocol/lib/src/package.dart`,
`MiniAppPackageBuilder` produced a normalized ZIP containing
`manifest.json`, `manifest.sig`, bytecode and assets.
`MiniAppPackageVerifier` checked the archive hash, manifest, individual
payload digests, file counts, per-file and total expanded sizes and paths.

In `ddm_demo/packages/mini_app_runtime/lib/src/`, `package_manager.dart`
handled cache hits, shared in-flight downloads, verification and atomic
installation. The historical `ddm_demo/tool/build_bytecode.sh` calculated
`runtimeId` from the engine, Dart, platform dill, host dill, dynamic
interface, compiler and configuration.

WeChat describes Zstandard, package reuse, deltas and QUIC/HTTP2.
Alipay builds packages separately. Douyin and Baidu also prepare code by
package. Quick App documents signed `.rpk`, `.rpks` and `.srpk` artifacts.
See [WeChat startup](https://developers.weixin.qq.com/miniprogram/dev/framework/performance/tips/start_process.html), [Alipay/IAP subpackages](https://miniprogram.alipay.com/docs/miniprogram/mpdev/basic_capabilities_subpackage_loading), [Douyin startup](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/experience-optimization/launch/process), [Baidu subpackages](https://smartprogram.baidu.com/docs/develop/framework/subpackages/), [Quick App subpackages](https://doc.quickapp.cn/framework/subpackage.html) and [Quick App packaging](https://doc.quickapp.cn/ide/package.html).

Despite a `modules` map, `MiniAppManager._loadDefinition` in
`mini_app_manager.dart` required exactly one `main` module. Every page
depended on the complete release. Code and resources shared one download,
verification and update unit. `HttpMiniAppArtifactTransport` in
`http_adapters.dart` collected the response in a `Uint8List` and the
verifier expanded all entries in memory.

There were no subpackages, prefetch, resumable transfers, streaming
verification, deltas or content deduplication. Exact runtime matching
reduced compatibility risk, but the release JSON held one `active`
artifact. Each supported runtime could need a separate build.

Model a business release as a snapshot mapping each runtime to immutable
packages. Decide whether assets can ship independently. Use real package
sizes and P95 first-open latency to prioritize more download mechanisms.
Flutter widgets already supply the view implementation.

## 2. Updates, cache and rollback

In the historical runtime sources, `MiniAppRelease.cacheKey` in
`release.dart` combined runtime ID, app ID, version, build ID and package
hash. `atomic_file_io.dart`, `package_store_io.dart` and
`release_store_io.dart` used temporary files and rename for package and
release pointers.

`CachingMiniAppReleaseCatalog` in `release_cache.dart` and
`MiniAppManager.open` in `mini_app_manager.dart` allowed fallback after
metadata network failures or timeouts. A candidate became active after
verification, loading and registration. Simulator checks kept a v1 session
on v1 during v2 rollout and let subsequent sessions select v2 or return to
v1 after manual rollback. The manual switch was a test fixture.

Platforms distinguish discovery, download and activation. A cold start
can check for updates and prepare a release for a later start or explicit
restart. See [WeChat updates](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/update-mechanism.html), [Alipay/IAP UpdateManager](https://miniprogram.alipay.com/docs/miniprogram/mpdev/api_update_updatemanager_overview), [Douyin runtime](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/runtime) and [Baidu UpdateManager.applyUpdate](https://smartprogram.baidu.com/docs/develop/api/open/UpdateManager-applyUpdate/).

### Missing behavior in the MVP

- Each open queried the remote active release. No background update or
  confirmed restart flow governed selection.
- Promotion preceded page creation and first frame. A rendering failure
  could leave the candidate active.
- Offline fallback covered metadata transport errors. Bad remote packages,
  bad signatures, DDM failures and corrupt cache hits lacked automatic
  recovery to the last healthy release.
- Corrupt files blocked a retry. Quotas, LRU, stable-version retention,
  low-disk handling and cross-version deduplication remained open.
- Old libraries and static state accumulated without version or memory limits.
- The development server changed an active pointer. Production still needed
  cohorts, minimum versions, emergency disablement, crash limits and a
  client convergence policy.

### Proposed recovery model

Keep `latestRelease` for discovery, `pendingRelease` for a verified candidate,
`currentRelease` for the last healthy local default and immutable
`sessionRelease` for each running app. Try pending on a cold start or
`applyUpdate()`. Promote it atomically after a health check. Quarantine an
attributable, recoverable package or runtime failure and try current.

Unknown pages, components and invalid arguments fail the request. A VM or
process crash can prevent recovery within that call. Component-only health
criteria required further work. An UpdateManager-style interface could
report discovery, download success or failure and restart requests while
keeping fallback and quarantine internal.

## 3. Execution and rendering

WeChat, Douyin and Baidu describe JavaScript logic and separate views
connected by the client. See [WeChat runtime environment](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/env.html), [Douyin runtime](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/runtime) and [Baidu runtime environment](https://smartprogram.baidu.com/docs/develop/framework/operating-environment/). The MVP shared one runtime.

```text
One FlutterEngine / root isolate / UI event loop / heap
  ├── Host AOT code
  ├── mini_app_sdk
  ├── DDM app v1 libraries
  ├── DDM app v2 libraries
  └── One Flutter widget tree
```

The module in
`ddm_demo/packages/feature_mini_app_hello_shared/lib/hello_mini_app.dart`
returned a `StatefulWidget`. The host in
`ddm_demo/app/lib/mini_app_mvp_app.dart` mounted it through `Navigator`.
This avoided a `setData` bridge but had three consequences.

- Synchronous work could block the host UI.
- Public Flutter members became ABI commitments and affected tree shaking.
- Themes, layout, semantics, errors and static state shared the host runtime.

Restricting `ddm_demo/dynamic_interface_mini_app.yaml` alone cannot provide
a sandbox. Isolated execution would require a different UI protocol because
live widgets cannot cross such a boundary.

## 4. Lifecycle and navigation

Mainstream stacks distinguish push, replacement, back, tab selection and
page reset. See [WeChat page routing](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/route.html), [Alipay getCurrentPages](https://miniprogram.alipay.com/docs/miniprogram/mpdev/framework_page_getcurrentpages) and [Douyin page routing](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/miniapp-framework/logic-layer/page-path).

The original `ddm_demo/packages/mini_app_sdk/lib/mini_app_sdk.dart` offered
`MiniAppNavigator.push/pop`, a Boolean session close flag and ordinary
widget `initState/build/dispose`. Builds can repeat and do not signal that
a page is ready. The prototype lacked app and page lifecycle events,
foreground and memory signals, callback cleanup, replacement, tabs, stack
limits, request ordering, entry scene, referrer and stack queries.

The 2026-09-08 proposal removed public Definition and Config wrappers. The
entry returns a reusable `MiniAppFactory` for new sessions. `MiniApp` exposes
`pageFactory` and `componentFactory` with arguments, `onLifecycle` and
`close`. The host manages versions, pages, components and resources.
Resumption and local navigation reuse the app. Without a route list,
validation occurs on request and default entry and preflight checks need
explicit rules. See the [framework design](flutter-ddm-mini-app-framework-design.md)
and [current SDK](../../pkgs/mini_app_sdk/README.md).

## 5. Host capabilities and privacy

Platforms mediate access to networking, files, storage, identity, payments,
location and media. Douyin describes host-mediated requests and recommends
least privilege and server-side handling of sensitive logic. See [Douyin startup](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/experience-optimization/launch/process) and
[Douyin security guide](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/security-requirements/security-development-guide).

The original `MiniPageContext` supplied navigation and package assets.
Missing capabilities included domain policies, private storage and quotas,
identity, payments, clipboard and media access, location, analytics, crash
attribution, host and cross-app navigation, consent and feature negotiation.

A narrow Material facade controls compile-time visibility. Runtime
authorization also needs an identity, scope, operation and permission
decision. Define a capability broker and version negotiation before
exposing plugins and host objects to many modules.

## 6. Publisher trust

The protocol checked canonical JSON, SHA-256 for the archive and files,
manifest signatures, runtime binding, declared entries, paths and expansion
limits. The remaining development constraints were significant.

- `DevHmacManifestSigner` in
  `ddm_demo/packages/mini_app_protocol/lib/src/signature.dart` used the same
  secret for signing and verification. The host received it through
  `ddm_demo/tool/mini_app_mvp_config.sh`. A client with the key could sign.
- Transport allowed HTTP and HTTPS. Release metadata lacked a signature,
  key ID, validity interval, channel binding and downgrade protection.
- Public-key rotation, revocation, emergency blocking, publisher identity
  and audit records remained open.
- Authenticating an archive left its code inside the shared host process.
- Local publish and rollback endpoints were loopback development tools.

Alipay documents package signing. WeChat and Douyin document client-side
verification. See [Alipay Mini Program overview](https://miniprogram.alipay.com/home), [WeChat startup](https://developers.weixin.qq.com/miniprogram/dev/framework/performance/tips/start_process.html) and [Douyin startup](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/experience-optimization/launch/process). A production design needs trusted
builds, asymmetric signatures, signed snapshots, replay and downgrade
protection and release auditing.

## 7. Assets and writable storage

The prototype signed and hashed assets per version and supported relative
reads from a pinned session. `VerifiedMiniAppPackage` kept all expanded
entries in an in-memory map, `assetBytes` copied on each call and
`_LoadedMiniAppDefinition` retained the package. This suited a text example
but scaled poorly to fonts, images and video.

Separate code, packaged assets, remote assets and user data. Define asset
URIs, per-app and per-user namespaces, quotas, migrations and independent
cleanup for code and data. File and stream reads, image decoding, fonts,
locale, density, theme variants, CDN policy and resource splitting can
follow measured requirements.

During normal teardown, finish pages, components and preparation work.
Deliver lifecycle events and call `MiniApp.close()` at most once. Drop
references to the app, widgets, context, capabilities and unused assets.
A hidden page, temporarily empty stack or component mounted inside another
app can still retain resources. Verified archives can remain on disk.

Logical cleanup cannot unload Dart libraries, type metadata or statics
from this VM. Keep the minimal creator and artifact identity needed for
future sessions. Avoid retaining closed apps, scopes and captured builders.
Process exit ultimately releases loaded code.

## 8. Failure isolation

Loading distinguished errors before VM entry from failures after possible
entry. Runtime loops, memory spikes, uncaught errors and plugin crashes
could still affect the entire host. A platform's separate logic and view
threads also give no general guarantee of separate OS processes.

Trusted first-party modules can share an isolate with attribution, memory
and version limits, page error handling and monitoring. Untrusted modules
would require a separate execution and security design with a message
protocol or declarative renderer.

## 9. Developer tooling and release controls

The repository had repeatable builds, analysis, protocol and runtime
tests, simulator smoke checks, online and offline cases, v1/v2 rollback
and checks against embedding bytecode or `.fma` in Runner.app.

Platform tools add preview, debugging, inspectors, dependency and size
analysis, source maps, symbol upload, compatibility checks, test releases,
credentials, review, staged rollout, role-based access, privacy declarations
and audit records. See [WeChat collaboration and releases](https://developers.weixin.qq.com/miniprogram/dev/framework/quickstart/release.html), [WeChat miniprogram-ci](https://developers.weixin.qq.com/miniprogram/dev/devtools/ci.html) and [Alipay/IAP version creation](https://miniprogram.alipay.com/docs/miniprogram/mp_lifecycle/upload).

Prioritize trusted CI, immutable artifacts, signing, compatibility tests
and approval records before building a full IDE or administration console.

## 10. Performance and observability

In the [historical size experiment](ddm-release-size-comparison.md), a
narrow interface added 2.54 MiB (18.2%) to Runner.app and 0.93 MiB (15.5%)
to the compressed IPA over the static baseline. A broad Material interface
retained significantly more AOT code and assets. These measurements belong
to that experiment.

Direct rendering avoids bridge serialization. Downloads, extraction, DDM,
application code and frame scheduling still compete within one process.
The MVP had smoke markers, `debugPrint` and raw errors. It lacked benchmarks
for first and repeat opens, peak memory, load time, first frame, successive
releases and UI stalls.

The study proposed these events.

```text
release.resolve
package.cache_hit
download.start/end
verify.start/end
install.end
ddm.load.start/end
module.register.end
page.create
page.first_frame / ready
session.close
```

Record app ID, version, build ID, runtime ID, package hash, path, cache
status and session ID. Aggregate P50/P95/P99, errors, crashes and automatic
fallbacks. WeChat and Douyin also distinguish metadata, download, verification,
injection and rendering. See [WeChat startup](https://developers.weixin.qq.com/miniprogram/dev/framework/performance/tips/start_process.html) and [Douyin startup](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/experience-optimization/launch/process).

## Historical priorities

**P0** covered first-party trust, the app contract, host lifecycle and
capabilities, release states and health checks, production signing,
multi-runtime artifacts, storage boundaries and event definitions.

**P1** covered subpackages, prefetch, eviction, deduplication, resumable
transfers, streaming verification, deltas, tabs, cross-app features,
dashboards, rollout tools, update UI and alerts after gathering real data.

A first-party Flutter design can retain direct widgets and a documented,
versioned `.fma` protocol. Add platform APIs as concrete needs emerge.

## Evidence

The comparison used the original `ddm_demo/` implementation, tests and build
scripts. See the [official sources](mini-app-runtime-official-sources.md),
[route study](mainstream-mini-app-routing.md) and
[framework history](flutter-ddm-mini-app-framework-design.md) for context.
