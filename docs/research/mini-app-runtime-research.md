# Dynamic distribution, packaging and on-demand loading

Research date 2026-08-26. This study focuses on WeChat, with comparisons
to Alipay, Douyin, Baidu, Quick App and the W3C MiniApp drafts. The
[official sources](mini-app-runtime-official-sources.md) distinguish
documented behavior, historical evidence and design inferences.

The Flutter prototype in section 10 is a historical snapshot. By 2026-10-28
the SDK could download, verify and cache `.fma` packages independently.
The example host no longer bundles those packages. See the
[SDK guide](../../pkgs/mini_app_sdk/README.md),
[tool guide](../../pkgs/mini_app_tool/README.md) and
[project overview](../../README.md).

## 1. Findings

A host embeds a versioned runtime for script execution, rendering, routing,
networking, permissions and native APIs. Developers submit constrained
projects. Tools compile their configuration, logic, views and assets into
versioned packages for platform review and distribution.

A launch prepares the packages needed for the entry page. Navigation can
trigger additional downloads. Downloading a package, injecting its code
and instantiating a page are separate stages. Lazy injection can reduce
work even when a package is already local.

Business releases evolve independently of the host. A cold start may
check synchronously or begin from cache while preparing a new release.
Activation typically happens on a later cold start or explicit restart.
The feasibility of the Flutter experiment still depends on distribution
policy, especially on iOS.

## 2. Six distinct units

| Unit | Responsibility | How it changes |
| --- | --- | --- |
| Host app | WeChat, Alipay, Douyin, Baidu or a Quick App platform | Store or system update |
| Base library or runtime | Engine integration, components, APIs and routing | Controlled host update |
| App package | Logic, templates, styles, configuration and resources | Reviewed release |
| Main package | Startup and tab pages, shared code and assets | Prepared at launch or regular subpackage entry |
| Subpackage | Group of pages with private logic and assets | Navigation, prefetch or asynchronous dependency |
| Page module | Scripts, structure, styles and components for one route | Injected and instantiated after preparation |

A stable runtime can execute a new business release using an approved API
and component set while keeping the base library and native code unchanged.

## 3. Runtime architecture

### Logic and views

WeChat calls its logic layer AppService. JavaScript handles data and events
and calls host capabilities through a bridge. Browser globals such as
`window` and `document` are unavailable. WXML, WXSS and WXS describe
structure, styling and lightweight view logic. Data travels to the view
and user events travel back. See [WeChat logic layer](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/), [WeChat view layer](https://developers.weixin.qq.com/miniprogram/dev/framework/view/) and [WeChat runtime environment](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/env.html).

| Platform | Logic | View |
| --- | --- | --- |
| iOS, iPadOS and macOS | JavaScriptCore | WKWebView |
| Android | V8 | Chromium-based XWeb |
| Windows | Chromium | Chromium |

Douyin describes JavaScriptCore and WKWebView on iOS and V8 and Mobile
Chrome on Android. The client relays asynchronous communication between
logic and multiple WebViews. See [Douyin runtime](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/runtime) and [Douyin startup](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/experience-optimization/launch/process). Alipay documents data
binding and differences between iOS JavaScriptCore and Android V8.
See [Alipay framework](https://miniprogram.alipay.com/docs/miniprogram/mpdev/framework_overview) and [Alipay JavaScript engine](https://miniprogram.alipay.com/docs/miniprogram/mpdev/framework_mini-program-javascript-engine).

### Why separate these layers?

The host can mediate sensitive calls, support multiple renderers, review
and cache releases independently, prewarm processes and engines, reuse
compiled results and control injection and lifecycle. The [W3C MiniApp Lifecycle](https://www.w3.org/TR/miniapp-lifecycle/) working
draft also describes separate logic and view layers. It is a general model.

## 4. From source to packages

### Project inputs

A typical WeChat project includes app and page JSON for routes, windows,
components, subpackages and preloading, JavaScript for App, Page and
Component logic, WXML templates, WXSS styles, WXS, images and fonts.
See [WeChat code structure](https://developers.weixin.qq.com/miniprogram/dev/framework/quickstart/code.html). Alipay uses AXML and ACSS. Douyin uses TTML and TTSS.

### Build and release

A useful model of the build process is as follows.

1. Read `app.json` and resolve pages, tabs, subpackages and components.
2. Validate references, file types, size, permissions and compatibility.
3. Transpile JavaScript, TypeScript and plugin inputs where applicable.
4. Group logic into loadable modules.
5. Compile templates and styles for the view layer.
6. Filter, compress and split assets according to package boundaries.
7. Generate version data and digests and upload the result.
8. Review and release to a cohort or all users.

WeChat documents compilation of WXSS and WXML to JavaScript and parallel
logic and view injection. Douyin describes similar TTML/TTSS compilation.
See [WeChat startup](https://developers.weixin.qq.com/miniprogram/dev/framework/performance/tips/start_process.html) and [Douyin startup](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/experience-optimization/launch/process). The WeChat preview builds and uploads code. Developers
then upload a version, submit it for review and release it. CI can preview,
upload and build npm dependencies. See [WeChat collaboration and releases](https://developers.weixin.qq.com/miniprogram/dev/framework/quickstart/release.html) and [WeChat miniprogram-ci](https://developers.weixin.qq.com/miniprogram/dev/devtools/ci.html).

Alipay explicitly documents a package signature for verification.
Other platforms' statements about verification leave the algorithm and
certificate chain open. See [Alipay Mini Program overview](https://miniprogram.alipay.com/home).

### Logical content and physical format

The durable concepts are the following.

```text
manifest/config
logic bundle(s)
view bundle(s)
static assets
package/version metadata
integrity/signature metadata
```

Third-party accounts of historical `.wxapkg` caches describe a header,
file index and data area, with files such as `app-config.json`,
`app-service.js` and `page-frame.html`. See [DETAILS.md](https://github.com/threecha/wxappUnpacker/blob/main/DETAILS.md). Client versions and
desktop or mobile platforms can differ, including additional encryption.
Limit analysis to authorized packages. These observations carry no
production compatibility guarantee.

The [W3C MiniApp Packaging](https://www.w3.org/TR/miniapp-packaging/) draft describes ZIP, `manifest.json`, `app.js`, page resources and
an optional signature block. Quick App explicitly documents signed release
artifacts. A full package uses `.rpk`. A split build produces `.rpks` with
a base and `.srpk` subpackages. See [Quick App subpackages](https://doc.quickapp.cn/framework/subpackage.html), [Quick App packaging](https://doc.quickapp.cn/ide/package.html) and [Quick App CLI builds](https://doc.quickapp.cn/ide/cli.html).

## 5. Distribution

```text
Developer sources
  → Tool or CI compilation and packaging
  → Platform upload
  → Review, version management and rollout
  → Metadata for available versions, minimum version, addresses and digests
  → CDN for main packages, subpackages, plugins and deltas
  → Host download, verification, caching and atomic activation
  → Runtime injection of logic and views
```

This lets a platform enforce review, permissions, content rules, staged
delivery, blocking, minimum versions and rollback.

WeChat resolves package addresses by page and version, downloads from a
CDN, verifies and caches packages, uses Zstandard compression and can
download deltas. It checks MD5 for package reuse, prefers QUIC and HTTP/2
and can preconnect to the CDN. Routing, prefetch and asynchronous
dependencies can all trigger downloads. See [WeChat startup](https://developers.weixin.qq.com/miniprogram/dev/framework/performance/tips/start_process.html).

## 6. Package boundaries

### Regular subpackages

WeChat accepts `app.json.subPackages` or `subpackages` with a root, pages
and an optional entry file. Other files and tab pages belong to the main
package. Regular subpackages can use themselves and the main package.
Synchronous imports across subpackages are restricted. See [WeChat subpackages](https://developers.weixin.qq.com/miniprogram/dev/framework/subpackages/basic.html).

The client prepares a subpackage before showing its page. At the time of
review the documented limits were 30 MB total and 2 MB per main package
or subpackage. Recheck quotas before release. See [WeChat subpackage loading](https://developers.weixin.qq.com/miniprogram/dev/framework/subpackages.html).

### Independent subpackages

A QR link or campaign can start in an independent subpackage. It must
supply its own scripts, templates, styles and components. The main `App`
may be absent until navigation reaches the main or a regular package.
See [WeChat independent subpackages](https://developers.weixin.qq.com/miniprogram/dev/framework/subpackages/independent.html).

### Prefetch

`preloadRule` selects packages on entry to a particular page with network
conditions such as `wifi` or `all`. It trades bandwidth and storage for
lower latency on the next transition. WeChat describes configuration-based
prefetch. Alipay and Douyin offer similar rules. See [WeChat subpackage preloading](https://developers.weixin.qq.com/miniprogram/dev/framework/subpackages/preload.html), [Alipay/IAP subpackages](https://miniprogram.alipay.com/docs/miniprogram/mpdev/basic_capabilities_subpackage_loading) and [Douyin subpackage preloading](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/basic-ability/subpackages/preload).

### Asynchronous dependencies

WeChat supports `componentPlaceholder` while fetching a component,
callbacks or `require.async()` for JavaScript and `wx.onLazyLoadError`
for failures. Routes, UI and dependencies all need to represent pending
work. See [WeChat asynchronous subpackages](https://developers.weixin.qq.com/miniprogram/dev/framework/subpackages/async.html).

## 7. Navigation

The page list and subpackage declarations form a static routing table.

| Call | Effect | Target |
| --- | --- | --- |
| `navigateTo` | Hide current page and push | Non-tab page |
| `redirectTo` | Destroy and replace the top | Non-tab page |
| `navigateBack` | Pop one or more pages | Existing page |
| `switchTab` | Clear ordinary pages and select a tab instance | Tab page |
| `reLaunch` | Recreate the page set | Declared page |

WeChat also describes retained tabs outside the active stack and ordered
route events. API success indicates a committed operation. The page can
still be pending. See [WeChat page routing](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/route.html), [Alipay getCurrentPages](https://miniprogram.alipay.com/docs/miniprogram/mpdev/framework_page_getcurrentpages) and [Douyin page routing](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/miniapp-framework/logic-layer/page-path).

### Example transition

For `navigateTo('/packageA/pages/detail?id=1')` the following model
summarizes the dependencies. The component names are illustrative.

```text
1. Parse URL
   - Normalize path and query and check the page declaration
   - Validate tab type, stack depth and page restrictions
2. Resolve the download unit
   - Main page requires the main package
   - Regular page requires main plus packageA
   - Independent direct entry can use packageA alone
3. Check cache for this version
   - Reuse a verified hit or completed preload
   - Otherwise resolve CDN address, download, verify, unpack and commit
4. Inject code
   - Register logic, prepare view code and styles, run the optional entry
   - Resolve plugins, components and asynchronous dependencies
5. Commit navigation
   - Update the stack and instantiate pages and components
   - Deliver onLoad and onShow, send initial data, then onReady after render
6. Handle failures
   - Offline, invalid package, full disk, eviction or incompatibility
   - Offer retry, keep the source, show an error or use a placeholder
```

Back navigation normally returns to a live page. Rebuilding a cached page
can also avoid a download. Prefetch can still leave verification, unpacking,
injection and rendering on the critical path. WeChat's
`lazyCodeLoading: "requiredComponents"` postpones unrelated injection.
Measure user-visible progress using page readiness, first frame, FMP or LCP
as appropriate. See [WeChat code injection](https://developers.weixin.qq.com/miniprogram/dev/framework/performance/tips/start_optimizeB.html).

## 8. Version consistency and rollback

WeChat may block launch on first access, a known update, a long absence
or a minimum version requirement. When permitted, failures fall back to a
local release. An asynchronous check can instead leave the current session
on the old release and prepare an update for the next cold start.
`wx.getUpdateManager()` can offer an explicit `applyUpdate()` restart.
The console supports local preference and minimum versions. The published
expectation under normal conditions was over 99% reach within 24 hours of
a full release. See [WeChat updates](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/update-mechanism.html).

Alipay's deprecated update guide records the intention to avoid mixing
in-memory versions. Treat its check intervals as historical. Douyin favors
the local release on cold start and checks asynchronously. Baidu's host
initiates the check and download. See [Alipay updates](https://miniprogram.alipay.com/docs/miniprogram/platform/update_mechanism), [Alipay/IAP UpdateManager](https://miniprogram.alipay.com/docs/miniprogram/mpdev/api_update_updatemanager_overview), [Douyin runtime](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/runtime) and [Baidu UpdateManager.applyUpdate](https://smartprogram.baidu.com/docs/develop/api/open/UpdateManager-applyUpdate/).

A server rollback can precede convergence on devices. Cache eligibility and
client check timing still matter. See [WeChat version rollback](https://developers.weixin.qq.com/doc/oplatform/openApi/OpenApiDoc/miniprogram-management/code-management/revertCodeRelease.html) and [Baidu authorized package rollback](https://smartprogram.baidu.com/docs/third/package/rollback/).

A custom system should track these consistency dimensions.

```text
appId
release/channel
appVersion
packageName
packageVersion/contentHash
runtimeMinVersion/runtimeMaxVersion
hostApiAbiVersion
backendSchemaVersion
signature/keyId
rollout cohort
```

Download fully, verify, stage in a temporary slot and switch the active
pointer atomically. Keep the last usable package intact. Roll back only to
a complete, signed release compatible with the host ABI.

## 9. Platform comparison

| Platform | Sources | Loading and updates | Artifact details |
| --- | --- | --- | --- |
| WeChat | JS, WXML, WXSS, JSON | Ordinary, independent and asynchronous packages, preloading and synchronous or asynchronous updates | Observed `.wxapkg` cache with private format |
| Alipay | JS, AXML, ACSS, JSON | On-demand packages, preload rules, whole builds for older SDKs and UpdateManager | Main and subpackages built separately |
| Douyin | JS, TTML, TTSS, JSON | Regular, independent and asynchronous packages, prefetch and cache-first cold starts | Compiled view JavaScript |
| Baidu | JS, SWAN, CSS, JSON | Cold-start checks and automatic downloads | Public tooling and update APIs |
| Quick App | JS, UX, CSS, manifest | Prioritize the base and destination, then preload other packages | Signed `.rpk` or `.rpks` with `.srpk` files |

## 10. Historical Flutter DDM experiment

The original demo could load Dart bytecode, call host APIs, return widgets
and maintain `StatefulWidget` state. At that point the host bundled the
modules as assets. The [framework design](flutter-ddm-mini-app-framework-design.md)
records the subsequent work.

### Reusable concepts

- `dynamic_interface.yaml` describes the interface between host and module.
- `feature_*.bytecode` resembles a subpackage. Distribution also needs
  identity, dependencies, digests and signatures.
- `loadModuleFromBytes` loads code. A package manager handles download
  state, verification, caching and rollback.
- Flutter routing can wait for a target and show loading or retry UI.
- Keep the shell, router, downloader, verifier and core APIs in the host.
  Less frequent features are candidates for modules.

A general Flutter app has different review and distribution constraints
from an established mini app platform. An overly broad Dart or Flutter
interface increases retained code, compatibility obligations and access
to host capabilities.

### Store policy risks

[App Review Guidelines 2.5.2](https://developer.apple.com/app-store/review/guidelines/) restricts downloaded code that introduces or changes functionality.
Remote Dart bytecode needs a dedicated review before distribution.
Interpretation alone does not establish eligibility.

The [Google Play Device and Network Abuse policy](https://support.google.com/googleplay/android-developer/answer/16559646?hl=en) restricts externally downloaded executables such as DEX, JAR and
SO files. Its interpreter exception has conditions concerning indirect
Android API access and compliance with other policies. Android also warns
about tampering and data exposure. See [Android dynamic code loading](https://developer.android.com/privacy-and-security/risks/dynamic-code-loading).

For iOS, assess data, assets, server-driven UI and store-managed resources.
For Android installation size, evaluate [Play Feature Delivery](https://developer.android.com/guide/playcore/feature-delivery). Remote interpreted code needs
a narrow API, signing, review, staged release, emergency disablement and
auditing.

## 11. Research priorities

### P0 — Release viability

1. Review distribution policy against actual bytecode, host exports and
   the release process. Distinguish resources, server-driven UI, scripts
   and downloaded functionality.
2. Assess file, network, MethodChannel and dynamic access. Define
   capabilities, domain restrictions, least privilege and sensitive API
   approvals.
3. Evaluate Ed25519 or ECDSA, signing of manifests and packages, key
   rotation, revocation, timestamps, downgrade and replay protection.
4. Version the ABI, define compatibility and deprecation windows, negotiate
   features and test a module-by-host matrix in CI.
5. Plan atomic slots, integrity checks, crash fallback, minimum versions,
   cohorts and emergency disablement.

### P1 — User experience and maintenance

6. Measure shared dependency duplication, main package growth, retained
   code and independent package costs.
7. Test offline, timeout, cancellation, concurrent routes, shared requests,
   backgrounding, disk exhaustion, verification and source disposal.
8. Compare quotas, LRU or value-based eviction, current and previous
   versions, content addressing, recovery and encryption at rest.
9. Measure static and predictive prefetch under network and background
   limits, bandwidth budgets and unused downloads.
10. Compare whole packages, file-level content addressing and bsdiff or
    zstd patches after establishing atomicity and recovery.
11. Track route, cache, download, verification, unpacking, injection, first
    frame and readiness. Break down P50/P95/P99, failure and rollback rates
    by host and package version.
12. Test backend schema compatibility during overlapping rollouts.

### P2 — Implementation evidence

13. Build a WeChat sample with regular and independent subpackages, preload
    and `require.async`. Record cold, cached, offline, update and navigation
    behavior on a device.
14. Compare authorized development, preview and release packages for
    contents, compression and version differences.
15. Try internal DDM distribution with a manifest, signatures, cache,
    loading UI and rollback before assessing store delivery.
16. Benchmark static Flutter, bundled DDM, remote full packages and deltas
    for installation size, cold start, initial and repeat navigation,
    memory and crashes.

## 12. Original loader experiment plan

Use a local HTTP server to simulate the CDN. The initial manifest proposal
included `moduleId`, `version`, `hash`, `signature`, `size`, `entry`,
`hostApiVersion`, `routes` and `dependencies`. Stage downloads, verify
SHA-256 and signatures, commit atomically and retain two versions for
rollback. Show loading, error and retry UI. Exercise missing APIs and ABI
mismatches with a narrow dynamic interface. Later designs changed the
route contract.

## 13. Confidence and open questions

Official documentation supports the layer model, source types, package
rules, navigation, caching, updates, template compilation and transport
optimizations. The resolver, loader and router sequence is an inferred
model. Private header fields, cache filenames and desktop encryption
details are unstable. Distribution eligibility requires separate review
by store, region and use case.

## 14. Targeted device checks

Use the documented behavior as the baseline. Build minimal samples for
gaps or conflicting accounts. For a quantitative comparison, record tap,
download completion, injection completion, `onLoad` and `onReady`. Include
weak networks, offline use, eviction, actual package sizes and failures
in later performance and stability testing.
