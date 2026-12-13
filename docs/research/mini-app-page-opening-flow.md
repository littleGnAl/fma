# How mini app platforms open pages

Reviewed on 2026-09-06, with additional startup research on 2026-09-10.
This study draws on public WeChat contracts and supporting Douyin and
Alipay/IAP documentation. It describes observable behavior. Thread
scheduling and exact callback interleaving remain unspecified.

As of 2026-10-28 the MVP discussion in sections 10 and 11 is historical.
See the [SDK guide](../../pkgs/mini_app_sdk/README.md),
[build tool guide](../../pkgs/mini_app_tool/README.md) and
[repository overview](../../README.md) for current instructions.

## 1. Three kinds of opening

This project calls a running app instance a session. The table describes
the usual main-package path. Independent subpackages can delay app
registration.

| Situation | Runtime | Page behavior | App initialization |
| --- | --- | --- | --- |
| No live instance | Cold start | Create the entry page | Run `onLaunch` once |
| Resume from background | Warm start | Restore or route according to the entry | Reuse the app |
| Internal navigation | Existing session | Create, reuse or remove pages | Reuse the app |

A cached package can support a cold start without a download. A prewarmed
engine or container alone says nothing about the app instance. See [WeChat runtime lifecycle](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/operating-mechanism.html),
[WeChat updates](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/update-mechanism.html), [Douyin runtime](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/runtime), [WeChat App](https://developers.weixin.qq.com/miniprogram/dev/reference/api/App.html) and [WeChat page routing](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/route.html).

## 2. WeChat external entry

| Entry | Cold start | Warm start |
| --- | --- | --- |
| Without `path` | Home or last page according to `restartStrategy` | Preserve browsing state |
| With `path` | Create the specified page | Reload the path through `autoReLaunch` |

Returning through recents and following a shared path can produce different
results. On a warm start, WeChat can replace the pages while keeping
AppService alive. On a cold start without a path, the default is home.
Returning to the same path requires explicit restoration of saved state
to reproduce the earlier UI. See [WeChat runtime lifecycle](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/operating-mechanism.html) and [WeChat page routing](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/route.html).

Douyin supplies `path`, `query`, `scene` and `showFrom` to `App.onShow`.
Alipay/IAP also delivers scheme entry parameters through `onShow`. Those
fields alone do not establish each platform's stack-reset policy.
See [Douyin App](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/miniapp-framework/logic-layer/start-app) and [Alipay/IAP app registration](https://miniprogram.alipay.com/docs/miniprogram/mpdev/framework_app_register-mini-program).

## 3. Backgrounding and destruction

WeChat backgrounds an app when the user closes its UI, leaves it, backgrounds
the host or locks the screen. Suspension can preserve memory while stopping
JavaScript. Inactivity or resource pressure can lead to destruction.
Douyin and Alipay/IAP describe similar transitions with different retention
policies. See [WeChat runtime lifecycle](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/operating-mechanism.html), [Douyin runtime](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/runtime) and [Alipay/IAP runtime](https://miniprogram.alipay.com/docs/miniprogram/mpdev/framework_mini-program-operation-mechanism).

A stable WeChat stack normally has at least one page after startup.
`navigateBack` fails on the last page. Closing the mini app UI therefore
requires a distinct operation. See [WeChat page routing](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/route.html).

## 4. App and page lifecycles

An ordinary launch initializes the app once. Foreground and background
changes trigger app show and hide events. WeChat's `getApp` returns the
shared app instance. Douyin also shares one instance across pages.
Independent subpackages can run before the main app registers.
See [WeChat App](https://developers.weixin.qq.com/miniprogram/dev/reference/api/App.html), [WeChat getApp](https://developers.weixin.qq.com/miniprogram/dev/reference/api/getApp.html), [Douyin App](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/miniapp-framework/logic-layer/start-app) and [WeChat independent subpackages](https://developers.weixin.qq.com/miniprogram/dev/framework/subpackages/independent.html).

| Page event | Meaning | Limit |
| --- | --- | --- |
| `onLoad(query)` | Load a new instance with entry arguments | Once per instance |
| `onShow()` | Show or foreground a page | Can precede the first render |
| `onReady()` | Complete initial rendering and allow view interaction | Data, images and components can still be pending |
| `onHide()` | Hide or background a page | The page can remain mounted |
| `onUnload()` | Remove a page | The app can remain live |

A new page normally follows `onLoad → onShow → onReady`. Douyin explicitly
allows a real component to replace a placeholder after `onReady`.
Transitions, callbacks, downloads and network responses can interleave.
See [WeChat Page](https://developers.weixin.qq.com/miniprogram/dev/reference/api/Page.html), [Douyin page lifecycle](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/miniapp-framework/logic-layer/page-lifecycle) and [Douyin placeholder lifecycle](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/custom-component/placeholder).

## 5. Page resets and app updates

| Operation | Effect |
| --- | --- |
| `navigateTo` and similar calls | Modify pages within the current version |
| `reLaunch` | Remove the pages and create a target in the same AppService |
| WeChat `autoReLaunch` | Perform a similar reset for warm entry with a path |
| `UpdateManager.applyUpdate()` | Restart the app on a prepared release |

WeChat page resets preserve the JavaScript environment, injected code and
global state. A target can still need additional packages. `applyUpdate`
requires a completed download and `onUpdateReady`. Douyin makes a similar
distinction. See [WeChat page routing](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/route.html), [WeChat UpdateManager.applyUpdate](https://developers.weixin.qq.com/miniprogram/dev/api/base/update/UpdateManager.applyUpdate.html), [Douyin tt.reLaunch](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/api/navigation/tt-re-launch) and [Douyin UpdateManager.applyUpdate](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/api/foundation/update/update-manager/update-manager-apply-update).

WeChat can synchronously update on cold start or start from cache while
preparing an update for a later cold start. A session-based design can pin
a release across page changes and end the session for explicit updates.
See [WeChat updates](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/update-mechanism.html).

## 6. Scope of the comparison

The platform documentation covers cold and warm starts, WeChat's path
rules, stack operations, lifecycle meanings and update restarts. It gives
no universal retention period, callback ordering or guarantee of cleanup
before a system kill. A host must define how to resume, deliver a new
entry, retain resources during replacement and reclaim sessions.

The English Alipay/IAP lifecycle references date from 2021. They document
that product line and have limited applicability to mainland Alipay in 2026.

## 7. Resolving a target

A useful description of external entry is `appId + path + query + scene`.
Douyin's cross-app API accepts an app ID and a path with an optional query.
Internal navigation already has the app context. See [Douyin cross-app navigation](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/api/open-interface/mini-app-forward/tt-navigate-to-mini-program) and [Douyin tt.navigateTo](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/api/navigation/tt-navigate-to).

Static `pages` and `subPackages[].pages` identify a page and its package.
`Page(...)` supplies its implementation. The framework prepares missing code
before instantiation. Multiple instances can reuse one definition. See the
[route comparison](mainstream-mini-app-routing.md) and [Douyin regular subpackages](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/basic-ability/subpackages/basic).

These contracts leave the online metadata format open. They establish
neither a full `app.json` download before lookup nor a fresh server route
table on every navigation.

## 8. Cold start at a specific page

The diagram shows dependencies. Environment preparation can start early
and overlap downloads and code loading. See [WeChat startup](https://developers.weixin.qq.com/miniprogram/dev/framework/performance/tips/start_process.html).

```mermaid
flowchart TD
  A[Receive app ID, target path and arguments] --> B[Identify a cold start]
  B --> C[Fetch or reuse metadata and select a release]
  C --> D[Resolve entry packages and use cache or download and verify]
  B --> E[Prepare or reuse a prewarmed runtime]
  D --> F[Load logic, page definitions and rendering code]
  E --> F
  F --> G[Create the target as the first page and pass arguments]
  G --> H[Run page lifecycle and render the first frame]
```

WeChat distinguishes metadata, package preparation, logic injection, view
injection and first render. Metadata and packages can both be cached.
A first visit may need the network. Subsequent cold starts need not use the
newest published release. See [WeChat startup](https://developers.weixin.qq.com/miniprogram/dev/framework/performance/tips/start_process.html) and [WeChat updates](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/update-mechanism.html).

For a direct link to a product page, ignoring additional plugins, the
following packages suffice.

| Target | Required packages | Initial page |
| --- | --- | --- |
| Main package | Main | Product |
| Regular subpackage | Main and target | Product |
| Independent subpackage | Target alone can suffice | Product, possibly before main app registration |

Loading the main package requires no intermediate home page. See [WeChat independent subpackages](https://developers.weixin.qq.com/miniprogram/dev/framework/subpackages/independent.html),
[Douyin independent subpackages](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/basic-ability/subpackages/independent), [WeChat runtime lifecycle](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/operating-mechanism.html) and [WeChat page routing](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/route.html).

On a regular entry the app launches and shows. The target receives
`onLoad(query)` and `onShow`, renders and reaches `onReady`. In the
documented WebView path, the logic layer supplies data while the view layer
combines structure and styles. Later network responses update that view.
Native renderers may use different internals. See [WeChat startup](https://developers.weixin.qq.com/miniprogram/dev/framework/performance/tips/start_process.html) and [Douyin startup](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/experience-optimization/launch/process).

## 9. Navigating inside a live app

Suppose A calls `navigateTo('/packageGoods/pages/detail?id=123')`.

1. Queue and validate the route and operation.
2. Resolve the target and package for the running release.
3. Reuse a verified package or download and check it, then load missing code.
4. Create the page, update the stack and drive lifecycle and rendering.

WeChat orders route events. Douyin lists a missing destination package as a
download trigger. Restricting lookup to a pinned release is the project's
interpretation of version consistency. See [WeChat page routing](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/route.html), [Douyin startup](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/experience-optimization/launch/process) and [WeChat updates](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/update-mechanism.html).

For ordinary non-tab pages outside picture-in-picture, the simplified order
is `A.onHide → B.onLoad(query) → B.onShow`, followed by `B.onReady` after
the first render. Returning unloads B and shows A without repeating A's
`onLoad`. Navigation success can precede page creation, transition and
rendering. It gives no proof of release health. See [WeChat page routing](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/route.html), [Douyin page routing](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/miniapp-framework/logic-layer/page-path) and [Douyin page lifecycle](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/miniapp-framework/logic-layer/page-lifecycle).

## 10. Early Flutter DDM prototype

The following paths and class names refer to the historical `ddm_demo/`
tree.

- `MiniAppManager.open` in
  `ddm_demo/packages/mini_app_runtime/lib/src/mini_app_manager.dart` selected
  a release and created a session on each call. `_FlutterMiniAppNavigator.push`
  in `ddm_demo/app/lib/mini_app_mvp_app.dart` already reused its bound
  session. External entry still needed rules for finding, resuming or
  replacing a running instance.
- The 2026-09-08 proposal resolved an `.fma` by app ID, obtained a
  `MiniAppFactory` from the main module, created a session app and called
  `pageFactory` or `componentFactory` with arguments. Public Definition and
  Config types were removed. A provider could serve components without
  opening a page. Provider sharing and subpackage lookup were separate
  questions at that stage.
- Hiding, page replacement and final termination require separate signals.
  A temporarily empty stack during replacement, mounted components or
  pending UI operations can all require continued retention.
- The proposal pinned `sessionRelease` to the instance. Applying an update
  would restart the app instance without restarting the Flutter process.
- Track acceptance, package readiness, code readiness, page creation and
  first frame separately. A visible frame is a minimal display check.

## 11. What can appear before a download finishes?

Additional review on 2026-09-10 distinguished three loading states.

| UI | Owner | What is already available |
| --- | --- | --- |
| Startup screen | Host | The entry request, possibly before app code |
| Async component placeholder | Containing page | A running page waiting for a component |
| Business skeleton | App page | A running page waiting for content |

Douyin first shows a host screen with icon, name and loading information
while preparing packages and code. Reading `page.js`, instantiating the
page and starting its lifecycle follow. WeChat removes startup loading
after the initial page render. Neither description specifies a native
controller or placeholder route in the business stack. See [Douyin execution flow](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/beginner/running-process) and [WeChat startup](https://developers.weixin.qq.com/miniprogram/dev/framework/performance/tips/start_process.html).

For internal navigation, a missing subpackage can delay the target.
Prefetch can reduce that delay. The platform may keep the source visible,
overlay loading or show a container. Animation timing, stack commit,
cancellation and failure handling depend on the host. See [Douyin launch optimization](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/experience-optimization/launch/optimize/launch-time) and [WeChat subpackage loading](https://developers.weixin.qq.com/miniprogram/dev/framework/subpackages.html).

Douyin can stream `ttpkg` files as they arrive. The first screen can become
interactive even if the remaining download later fails. The actual
requirement is availability of the page's necessary code and resources.
This study makes no assumption about streaming support across all client
versions. See [Douyin streaming](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/basic-ability/data-load/what-is-data-loading).

### Project application

A host container can handle cancellation, retry and error UI while runtime
services download, verify and load code. Start the target's lifecycle only
when the code is available. The 2026-09-10 design put these choices inside
`MiniAppNavigator` and exposed `splashWidgetBuilder` for customization.
An existing app can push a page directly. An installed package alone still
requires code loading and app creation. Avoid an artificial wait on the
fast path. See the [framework design](flutter-ddm-mini-app-framework-design.md)
and [SDK guide](../../pkgs/mini_app_sdk/README.md).
