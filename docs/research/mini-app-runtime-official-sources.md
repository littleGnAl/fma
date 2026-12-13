# Mini app runtimes and distribution in official documentation

Research date 2026-08-26. This review uses vendor documentation, official
source repositories and public APIs for WeChat, Alipay/IAP, Douyin and Baidu
Smart Programs. It excludes third-party observations of private archives.

## 1. Common distribution model

Developers build templates, styles, JavaScript, configuration and resources
into a versioned main package and optional subpackages. The platform
manages upload, review and release. A host obtains metadata such as version,
permissions and configuration before fetching the corresponding packages.

The package is the usual unit of download, verification, caching and code
injection. A page change within a cached package primarily changes the page
stack. Crossing into a missing package can require a download. Preloading
moves this work earlier.

Platforms can check for updates at cold start. Some paths block on an
update. Others start from cache and prepare a release for the next cold
start or an explicit restart. The Alipay FAQ describing the latter behavior
dates from 2019. Its timing is historical.

## 2. From source to runtime

```text
Source
  ├─ App and page JSON, tabs, package declarations and preload rules
  ├─ WXML/WXSS, AXML/ACSS, TTML/TTSS or SWAN/CSS
  ├─ JavaScript logic
  └─ Static resources
       │
       ▼ IDE or platform build
Versioned artifacts
  ├─ Manifest and metadata
  ├─ Main package
  ├─ Regular subpackages
  ├─ Independent subpackages where supported
  └─ Separately versioned plugins or libraries where supported
       │
       ▼ Upload, review, staged or full release
Platform package service and CDN
       │
       ▼ Resolve metadata, select version, download, verify and cache
Container
  ├─ Logic layer running developer JavaScript
  ├─ WebView or platform renderer
  ├─ Native bridge for communication, networking and controlled APIs
  └─ Router managing the stack and waiting for package preparation
```

This diagram combines documented responsibilities. The vendors have not
published a single shared manifest format or internal class model.

## 3. Runtime environments

| Platform | Publicly documented behavior |
| --- | --- |
| WeChat | The client embeds a base library. Apple platforms use JavaScriptCore and WKWebView in the described configuration. Android uses V8 and XWeb. Developers can set a minimum base version. See [WeChat runtime environment](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/env.html). |
| Douyin | A WebView handles TTML/TTSS. JSC or V8 executes logic. The client mediates asynchronous communication and network requests. See [Douyin startup](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/experience-optimization/launch/process) and [Douyin runtime](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/runtime). |
| Baidu | Separate logic and rendering threads use JSC on recent iOS clients, V8 on recent Android clients and WebView/T7 for rendering. See [Baidu Smart Program overview](https://smartprogram.baidu.com/docs/develop/api/open/) and [Baidu runtime environment](https://smartprogram.baidu.com/docs/develop/framework/operating-environment/). |
| Alipay/IAP | The international overview describes a secure app container, compilation and signing. It gives less detail about current engines and threads. See [Alipay Mini Program overview](https://miniprogram.alipay.com/home). |

Separating logic and rendering helps a host control DOM access, device
permissions, networking and lifecycle. Bridge serialization also helps
explain the cost of data synchronization such as `setData`. Alipay's
precise thread and renderer configuration requires separate evidence.

## 4. Build outputs

### WeChat

`app.json.subPackages` determines boundaries. Other directories and tabs
belong to the main package. Regular subpackages can use their own code
and the main package. Synchronous references to other subpackages are
restricted. See [WeChat subpackages](https://developers.weixin.qq.com/miniprogram/dev/framework/subpackages/basic.html).

The host injects configuration and logic into the JavaScript engine and
compiled WXML/WXSS into the view layer. WeChat documents Zstandard
compression, incremental updates, preferred QUIC/HTTP2 transport and
MD5-based package reuse. See [WeChat startup](https://developers.weixin.qq.com/miniprogram/dev/framework/performance/tips/start_process.html). These details leave the archive format,
full manifest, delta encoding, signing scheme and key rotation unspecified.

### Alipay/IAP

AXML, ACSS, JavaScript and other files become a signed package for upload.
The startup page and tabs stay in the main package. Separate builds can
duplicate shared JavaScript across packages. A regular subpackage can
depend on itself and the main package. Preview, Debug and Upload Version
trigger package builds. A changed DSL version requires an upload.
See [Alipay Mini Program overview](https://miniprogram.alipay.com/home), [Alipay/IAP subpackages](https://miniprogram.alipay.com/docs/miniprogram/mpdev/basic_capabilities_subpackage_loading) and [Alipay/IAP version creation](https://miniprogram.alipay.com/docs/miniprogram/mp_lifecycle/upload).

International documentation targets super apps integrating the IAP SDK.
Check mainland client requirements separately. See the historical [Alipay integration FAQ](https://github.com/AlipayDocs/open-docs/blob/main/support/%E6%94%AF%E4%BB%98%E5%AE%9D%E5%B0%8F%E7%A8%8B%E5%BA%8F/%E5%B8%B8%E8%A7%81%E9%97%AE%E9%A2%98/%E5%B0%8F%E7%A8%8B%E5%BA%8F%E6%8E%A5%E5%85%A5%E5%B8%B8%E8%A7%81%E9%97%AE%E9%A2%98.md).

### Douyin

The main package includes the default entry, tabs and shared JavaScript and
assets. The logic layer loads configuration, `app.js` and page scripts.
The view receives TTML/TTSS compiled to JavaScript. The IDE uploads a test
package with a version and changelog before testing, review and staged or
full rollout. See [Douyin subpackages](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/basic-ability/subpackages/introduction), [Douyin startup](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/experience-optimization/launch/process) and [Douyin release process](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/introduction/develop-process/publish).

### Baidu

The main package includes files outside the configured roots and home
tabs. Ordinary subpackages can reference the main package and themselves.
Direct JavaScript references between them are restricted. Developer tools
compile versioned projects and can generate source maps for diagnosing
production errors. These references leave compression, container and
signature formats open. See [Baidu subpackages](https://smartprogram.baidu.com/docs/develop/framework/subpackages/), [Baidu Smart Program overview](https://smartprogram.baidu.com/docs/develop/api/open/), [Baidu custom compilation](https://smartprogram.baidu.com/docs/develop/devtools/smartappdebug_function_compilation/) and [Baidu JavaScript errors](https://smartprogram.baidu.com/docs/develop/function/jserror_deal/).

## 5. Package types and preloading

| Type | Startup and dependencies | References |
| --- | --- | --- |
| Main | Default entry, tabs and common code. Synchronous dependencies on regular subpackages are restricted. | [WeChat subpackages](https://developers.weixin.qq.com/miniprogram/dev/framework/subpackages/basic.html), [Alipay/IAP subpackages](https://miniprogram.alipay.com/docs/miniprogram/mpdev/basic_capabilities_subpackage_loading), [Douyin subpackages](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/basic-ability/subpackages/introduction), [Baidu subpackages](https://smartprogram.baidu.com/docs/develop/framework/subpackages/) |
| Regular | Direct entry requires both the main and target packages. | Same platform guides |
| Independent | Can start alone. Entering main or regular pages later can require the main package and deferred App registration. | [WeChat independent subpackages](https://developers.weixin.qq.com/miniprogram/dev/framework/subpackages/independent.html), [Douyin independent subpackages](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/basic-ability/subpackages/independent), [Baidu independent subpackages](https://smartprogram.baidu.com/docs/develop/framework/subpackages_independent/) |
| Preloaded | Fetch a later package on a configured page and network condition. Keep dependency rules unchanged. | [WeChat subpackage preloading](https://developers.weixin.qq.com/miniprogram/dev/framework/subpackages/preload.html), [Alipay/IAP subpackages](https://miniprogram.alipay.com/docs/miniprogram/mpdev/basic_capabilities_subpackage_loading), [Douyin subpackage preloading](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/basic-ability/subpackages/preload), [Baidu subpackage preloading](https://smartprogram.baidu.com/docs/develop/framework/subpackages_preload/) |

The Alipay/IAP guide reviewed here leaves independent subpackage support
unspecified. WeChat and Douyin describe configuration through `preloadRule`.
Baidu also provides `loadSubPackage`. Network defaults, size quotas and
minimum library versions vary.

## 6. Navigation and downloads

The common stack operations are `navigateTo` to push a non-tab page,
`redirectTo` to replace the top, `navigateBack` to pop pages, `switchTab`
to select a tab and remove applicable ordinary pages, and `reLaunch` to
replace the page set. WeChat keeps AppService alive across `reLaunch`.
See [WeChat page routing](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/route.html), [Alipay/IAP my.navigateTo](https://miniprogram.alipay.com/docs/miniprogram/mpdev/api_ui_route_navigateto), [Alipay getCurrentPages](https://miniprogram.alipay.com/docs/miniprogram/mpdev/framework_page_getcurrentpages), [Douyin page routing](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/miniapp-framework/logic-layer/page-path) and [Baidu routing](https://smartprogram.baidu.com/docs/develop/framework/function/).

| Target | Necessary work |
| --- | --- |
| Same cached package | Validate the route, update the stack, load required code and render. This follows from the stack and cache model. |
| Missing regular subpackage | Resolve, download and verify it, ensure the main package is ready, load code and show the page. |
| Previously visited or preloaded package | Usually reuse cached bytes. Code injection and instantiation still cost time. |
| First main or regular page from an independent package | Prepare the main package and any target subpackage and register the main app as needed. |

WeChat lists routing, preloading and asynchronous dependencies as download
triggers. Douyin describes the delay on a first subpackage visit. Baidu
shows the target after downloading. Alipay/IAP initially loads the main
package and loads subpackages upon access. See [WeChat startup](https://developers.weixin.qq.com/miniprogram/dev/framework/performance/tips/start_process.html), [Douyin startup](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/experience-optimization/launch/process), [Douyin launch optimization](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/experience-optimization/launch/optimize/launch-time), [Baidu subpackages](https://smartprogram.baidu.com/docs/develop/framework/subpackages/) and [Alipay/IAP subpackages](https://miniprogram.alipay.com/docs/miniprogram/mpdev/basic_capabilities_subpackage_loading).

A cross-app operation specifies a target app ID and page under platform
permissions. It can require resolving metadata, selecting a release and
preparing the destination entry. Baidu even supports prefetching another
app's package. See [Alipay navigateToMiniProgram](https://github.com/AlipayDocs/open-docs/blob/main/mini/api/%E5%BC%80%E6%94%BE%E8%83%BD%E5%8A%9BAPI/%E5%B0%8F%E7%A8%8B%E5%BA%8F%E7%9B%B8%E4%BA%92%E8%B7%B3%E8%BD%AC/my.navigateToMiniProgram.md) and [Baidu swan.downloadPackage](https://smartprogram.baidu.com/docs/develop/api/open/swan-downloadPackage/).

## 7. Updates, caching and activation

### WeChat

The client periodically checks recently used apps. A known update or long
absence can trigger a blocking check. Failure can still permit launch of an
older local release. Otherwise a cold start can check asynchronously and
activate the new package at the next cold start or through
`wx.getUpdateManager`. Operators can favor local versions or set a minimum
version. The published goal of over 99% coverage within 24 hours of a full
release describes normal conditions. See [WeChat updates](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/update-mechanism.html).

Rollback can target a previous or specified historical release. The
documented API retains up to five recent releases or rollbacks and limits
consecutive reversions. See [WeChat version rollback](https://developers.weixin.qq.com/doc/oplatform/openApi/OpenApiDoc/miniprogram-management/code-management/revertCodeRelease.html).

### Alipay/IAP

The client initiates downloads. The singleton update manager delivers
`onUpdateReady` after success. `applyUpdate` restarts on the new release.
See [Alipay/IAP UpdateManager](https://miniprogram.alipay.com/docs/miniprogram/mpdev/api_update_updatemanager_overview) and [Alipay/IAP onUpdateReady](https://miniprogram.alipay.com/docs/miniprogram/mpdev/api_update_updatemanager_updateready). The FAQ updated on 2019-02-18 describes a stable
in-memory package until close. Its half-hour and daily intervals are
historical. See [Alipay integration FAQ](https://github.com/AlipayDocs/open-docs/blob/main/support/%E6%94%AF%E4%BB%98%E5%AE%9D%E5%B0%8F%E7%A8%8B%E5%BA%8F/%E5%B8%B8%E8%A7%81%E9%97%AE%E9%A2%98/%E5%B0%8F%E7%A8%8B%E5%BA%8F%E6%8E%A5%E5%85%A5%E5%B8%B8%E8%A7%81%E9%97%AE%E9%A2%98.md).

The international platform supports pilot testing, percentage rollouts,
cancellation and full release. Roles include rollback permission. These
references leave client convergence timing unspecified. See [Alipay/IAP release overview](https://miniprogram.alipay.com/docs/miniprogram/mp_lifecycle/release) and [Alipay/IAP member roles](https://miniprogram.alipay.com/docs-alipayconnect/miniprogram_alipayconnect/platform/merchant_member-role).

### Douyin

Cold starts prefer the cache and check asynchronously. A first visit or
cleared cache requires a blocking download. A downloaded update normally
takes effect on the next cold start or through `getUpdateManager`. The
platform describes compression, streaming, reuse and deltas without
publishing their encodings. See [Douyin runtime](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/runtime) and [Douyin startup](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/experience-optimization/launch/process).

The console supports staged or full release and rollback to the previous
version. A rollback within minutes refers to the management operation.
Devices can retain cached versions longer. See [Douyin development flow](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/introduction/develop-process/privacy-policy-process-guidelines).

### Baidu

The host checks on cold start, downloads new versions and fires
`onUpdateReady`. `applyUpdate` can force a restart. The 2018 archive
describes asynchronous checks, expiry and idle prefetch. Values such as
`maxAge` are historical. The public rollback API takes a package ID and
warns of an activation delay. See [Baidu UpdateManager.applyUpdate](https://smartprogram.baidu.com/docs/develop/api/open/UpdateManager-applyUpdate/), [Baidu package update archive](https://smartprogram.baidu.com/developer/article.html?id=NzA%3DAPP1F77158142AA8CA8EDF9E2B07DBCF68B) and [Baidu authorized package rollback](https://smartprogram.baidu.com/docs/third/package/rollback/).

### Consistency

The common distinction is between obtaining an update and activating it.
A practical cache could use `(appId, appVersion, packageId/hash)` and pin a
compatible package set per live session. Actual keys, LRU rules, quotas
and eviction thresholds remain implementation choices.

## 8. Security boundaries

- Platforms control uploads, review, release, selection and download.
  Alipay documents signing. WeChat and Douyin document client verification.
  See [Alipay Mini Program overview](https://miniprogram.alipay.com/home), [WeChat startup](https://developers.weixin.qq.com/miniprogram/dev/framework/performance/tips/start_process.html) and [Douyin startup](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/experience-optimization/launch/process).
- The host mediates capabilities. Douyin explicitly channels networking
  and thread communication through the client. Its security guide calls for
  least privilege, HTTPS and server-side authorization. See [Douyin startup](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/experience-optimization/launch/process) and [Douyin security guide](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/security-requirements/security-development-guide).
- Baidu's `X-Swan-Token` and timestamp concern the origin of business API
  requests. Package signatures serve a separate purpose. See [Baidu security guide](https://smartprogram.baidu.com/docs/develop/function/security_development/).
- Douyin's IDE provides static review checks before formal review.
  See [Douyin review prechecks](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/dev-tools/developer-instrument/quality/audits-pre-check).

MD5-based reuse provides no publisher authentication. The sources do not
establish a common signing algorithm, certificate chain or key rotation
scheme. Keep app secrets, payment signing keys and authorization decisions
on the server. CDN access controls, additional package encryption,
per-resource hashes, sandbox protections and device debugging controls
require separate evidence.

## 9. Key differences

| Platform | Independent entry | Prefetch | Rollback |
| --- | --- | --- | --- |
| WeChat | Documented | Configuration | Selected recent version |
| Alipay/IAP | Unconfirmed in the reviewed guide | Configuration | Role and rollout cancellation documented |
| Douyin | Documented | Configuration | Previous version through console |
| Baidu | Documented | Configuration and API | Package ID, delayed activation |

## 10. Open research questions

1. Compare preview, test and release outputs for equivalent projects using
   build reports, package sizes and source maps. Check tree shaking, asset
   deduplication, transpilation and obfuscation.
2. Measure routing callbacks against download completion, `onLoad`, failure,
   timeout, cancellation, repeated taps and foreground changes.
3. Determine storage quotas, LRU or TTL rules, independent eviction,
   upgrades and low-storage behavior.
4. Check delta granularity, multi-version paths, verification and atomic
   fallback to a full package.
5. Verify compatible versions across packages, plugins and libraries during
   rollout and rollback. Plan server support for concurrent releases.
6. Compare distribution, minimum versions and rollback of base libraries.
7. Study separately versioned plugins, dynamic libraries and asynchronous
   dependencies as distinct review and download units.
8. Compare cross-app selection, prewarming, back stacks, origin checks,
   `extraData` limits and development permissions.
9. Test Skyline, WebView, native components, same-layer rendering and
   overlay effects on transitions and reuse.
10. Model signing, domains, JS API permissions, authorization, privacy,
    review and source map protection separately.
11. Measure metadata, download, verification, injection, routing, first
    frame and interactivity. Check package and cache visibility in metrics.
12. Exercise unavailable CDNs, failed verification, full disks, missing
    rollback releases, minimum version blocks and backend incompatibility.

## 11. Suggested experiments

Build the same small app on each platform. Put home, tabs and a shared
module in the main package. Give A a page and unique resources. Have B use
the shared module and test cross-package references. Enable an independent
C where supported. Preload A from home and B from A. Log app and page
events, route callbacks, connectivity, release and entry scene.

Compare first and repeat cold starts, warm starts, package and data cache
clears, Wi-Fi, cellular and offline use, uncached transitions, subpackage
changes, direct C entry followed by main, the first two starts after N+1,
termination during download, staged rollout and rollback.

Prefer official performance panels, APIs, IDE analysis and lifecycle logs.
Label any authorized black-box observations separately from platform
guarantees.

## 12. Implications for a custom container

A candidate design includes a release catalog mapping app ID, channel and
version to a manifest, reproducible builds with hashes and source maps,
and release controls for review, rollout, minimum versions and rollback.

A package manager can handle resumable downloads, concurrency, signature
verification, atomic installation, eviction and delta fallback. A runtime
mediates rendering, network domains and API permissions. A router prepares
destinations before commit and handles concurrency and failure.

Pin compatible packages and plugins for a session. Measure each preparation
and rendering stage separately. Publisher authentication, platform review,
key rotation, server authorization and privacy remain distinct controls.
This division of responsibilities is a design inference.
