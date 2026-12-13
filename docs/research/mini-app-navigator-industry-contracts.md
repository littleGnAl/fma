# Navigation APIs and runtime contracts

Researched on 2026-09-10 and updated on 2026-10-28. This study compares
public WeChat, mainland Alipay (AlipayDocs) and Douyin contracts. It covers
targets, results, integration, stack ownership and concurrent requests.

The project excluded `reLaunch` and implicit stack clearing on 2026-09-16.
The earlier proposal to reset a target's stack on cross-app entry was
withdrawn. See the [SDK contract](mini-app-sdk-contract-draft.md),
[SDK guide](../../pkgs/mini_app_sdk/README.md) and
[tool guide](../../pkgs/mini_app_tool/README.md).

## 1. Page paths and application identities

The platforms offer separate operations for opening a page and launching
another app. The runtime prepares code, manages the stack and delivers
lifecycle events. See [WeChat wx.navigateTo](https://developers.weixin.qq.com/miniprogram/dev/api/route/wx.navigateTo.html), [WeChat navigateToMiniProgram](https://developers.weixin.qq.com/miniprogram/dev/api/navigate/wx.navigateToMiniProgram.html) and [Douyin execution flow](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/beginner/running-process).

| Operation | WeChat | Alipay | Douyin |
| --- | --- | --- | --- |
| Local page | `wx.navigateTo({url})` | `my.navigateTo({url})` | `tt.navigateTo({url, query})` |
| Another app | `wx.navigateToMiniProgram({appId, path, extraData})` or short link | `my.navigateToMiniProgram({appId, path, query, extraData})` | `tt.navigateToMiniProgram({appId, path, extraData})` |
| Return to caller | `wx.navigateBackMiniProgram({extraData})` | `my.navigateBackMiniProgram({extraData})` | `tt.navigateBackMiniProgram({extraData})` |

A local URL is a page path with an optional query. Douyin merges a separate
`query` with the URL under its own duplicate-key rules. See [WeChat wx.navigateTo](https://developers.weixin.qq.com/miniprogram/dev/api/route/wx.navigateTo.html), [Alipay navigateTo](https://raw.githubusercontent.com/AlipayDocs/open-docs/main/mini/api/%E5%9F%BA%E7%A1%80API/%E7%95%8C%E9%9D%A2/%E8%B7%AF%E7%94%B1/my.navigateTo.md)
and [Douyin tt.navigateTo](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/api/navigation/tt-navigate-to).

For cross-app calls, `appId` selects an app, `path` selects a page and
`extraData` carries inter-app data. Alipay separates page query parameters
from the launch `query` delivered to the app's launch or show callback.
See [WeChat navigateToMiniProgram](https://developers.weixin.qq.com/miniprogram/dev/api/navigate/wx.navigateToMiniProgram.html), [Alipay navigateToMiniProgram](https://github.com/AlipayDocs/open-docs/blob/main/mini/api/%E5%BC%80%E6%94%BE%E8%83%BD%E5%8A%9BAPI/%E5%B0%8F%E7%A8%8B%E5%BA%8F%E7%9B%B8%E4%BA%92%E8%B7%B3%E8%BD%AC/my.navigateToMiniProgram.md) and [Douyin navigateToMiniProgram](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/api/open-interface/mini-app-forward/tt-navigate-to-mini-program/).

```javascript
// Open a detail page in this app.
wx.navigateTo({ url: '/pages/detail/index?id=42' });

// Open a detail page in another app.
wx.navigateToMiniProgram({
  appId: 'target-app-id',
  path: 'pages/detail/index?id=42',
  extraData: { source: 'cart' },
});
```

An external URI format can coexist with structured internal calls.

## 2. Stack operations, results and errors

| API | Stack effect | Rough Flutter equivalent |
| --- | --- | --- |
| `navigateTo` | Keep the current page and add a page | Push |
| `navigateBack({delta})` | Return one or more levels | Pop or pop until |
| `redirectTo` | Close and replace the current page | Replace |
| `reLaunch` | Close all pages and open a target | Reset |
| `switchTab` | Select a tab and remove applicable non-tab pages | Tab selection |

Tab retention and root-page handling vary. See [WeChat page routing](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/route.html) and [Douyin page routing](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/miniapp-framework/logic-layer/page-path).

### Call completion

`success` indicates navigation call success. `fail` reports failure.
`complete` runs in either case. Some WeChat APIs provide a Promise if the
caller supplies none of those callbacks. The Promise tracks the same API
operation. See [WeChat API conventions](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/api.html), [Alipay navigateTo](https://raw.githubusercontent.com/AlipayDocs/open-docs/main/mini/api/%E5%9F%BA%E7%A1%80API/%E7%95%8C%E9%9D%A2/%E8%B7%AF%E7%94%B1/my.navigateTo.md) and [Douyin tt.navigateTo](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/api/navigation/tt-navigate-to).

WeChat considers a route committed before page creation, transition or
destruction necessarily happens. Alipay may report success when a target
is unpublished and subsequently show a platform notice. An application
health check must observe initialization and rendering separately.
See [WeChat page routing](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/route.html) and [Alipay navigateToMiniProgram](https://github.com/AlipayDocs/open-docs/blob/main/mini/api/%E5%BC%80%E6%94%BE%E8%83%BD%E5%8A%9BAPI/%E5%B0%8F%E7%A8%8B%E5%BA%8F%E7%9B%B8%E4%BA%92%E8%B7%B3%E8%BD%AC/my.navigateToMiniProgram.md).

### Returning application data

WeChat and Alipay expose `events` and `success.eventChannel` on
`navigateTo`. The target can communicate with its opener throughout its
lifetime. `navigateBack` has no generic Flutter-style result. See [WeChat wx.navigateTo](https://developers.weixin.qq.com/miniprogram/dev/api/route/wx.navigateTo.html),
[Alipay navigateTo](https://raw.githubusercontent.com/AlipayDocs/open-docs/main/mini/api/%E5%9F%BA%E7%A1%80API/%E7%95%8C%E9%9D%A2/%E8%B7%AF%E7%94%B1/my.navigateTo.md), [WeChat navigateBack](https://developers.weixin.qq.com/miniprogram/dev/api/route/wx.navigateBack.html) and [Alipay navigateBack](https://raw.githubusercontent.com/AlipayDocs/open-docs/main/mini/api/%E5%9F%BA%E7%A1%80API/%E7%95%8C%E9%9D%A2/%E8%B7%AF%E7%94%B1/my.navigateBack.md).

Cross-app returns deliver `extraData` to the caller's `onShow`. See [WeChat navigateBackMiniProgram](https://developers.weixin.qq.com/miniprogram/dev/api/navigate/wx.navigateBackMiniProgram.html),
[Alipay navigateBackMiniProgram](https://raw.githubusercontent.com/AlipayDocs/open-docs/main/mini/api/%E5%BC%80%E6%94%BE%E8%83%BD%E5%8A%9BAPI/%E5%B0%8F%E7%A8%8B%E5%BA%8F%E7%9B%B8%E4%BA%92%E8%B7%B3%E8%BD%AC/my.navigateBackMiniProgram.md) and [Douyin navigateBackMiniProgram](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/api/open-interface/mini-app-forward/tt-navigate-back-mini-program). The [Douyin tt.navigateTo](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/api/navigation/tt-navigate-to) reference lists `errMsg` on success. That page alone
does not establish what other channels Douyin may offer.

### Cancellation

A missing path, wrong page type or stack limit can prevent navigation.
Cross-app calls can also require permission and user confirmation. Douyin
requires a click and reports a canceled confirmation through `fail`.
WeChat likewise documents cancellation. This conveys no general download
abort capability. WeChat considers a committed route irrevocable.
See [Douyin tt.navigateTo](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/api/navigation/tt-navigate-to), [Douyin navigateToMiniProgram](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/api/open-interface/mini-app-forward/tt-navigate-to-mini-program/), [WeChat navigateToMiniProgram](https://developers.weixin.qq.com/miniprogram/dev/api/navigate/wx.navigateToMiniProgram.html) and [WeChat page routing](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/route.html).

## 3. Host integration

App code calls `wx`, `my`, `tt` or a `navigator` component. Douyin's host
shows startup UI, handles package caching and downloads, initializes the
app and supplies `App`, `Page` and `tt`. See [Douyin execution flow](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/beginner/running-process) and [Alipay navigateTo](https://raw.githubusercontent.com/AlipayDocs/open-docs/main/mini/api/%E5%9F%BA%E7%A1%80API/%E7%95%8C%E9%9D%A2/%E8%B7%AF%E7%94%B1/my.navigateTo.md).

WeChat supplies `this.router` and `this.pageRouter`. Both resolve relative
to the page in page code. Within a component, the former resolves relative
to the component and the latter to its containing page. See [WeChat Router](https://developers.weixin.qq.com/miniprogram/dev/reference/api/Router).

This motivates binding `MiniAppNavigator.of(context)` to its source.
Flutter hosts still install the runtime and navigation adapter and choose
the navigator key and splash presentation.

## 4. Page, app and plugin boundaries

WeChat normally keeps at least one page in a live stack. Alipay fails
`navigateBack` at the last page and offers a separate app exit operation.
See [WeChat page routing](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/route.html) and [Alipay navigateBack](https://raw.githubusercontent.com/AlipayDocs/open-docs/main/mini/api/%E5%9F%BA%E7%A1%80API/%E7%95%8C%E9%9D%A2/%E8%B7%AF%E7%94%B1/my.navigateBack.md).

In Alipay, A → B → an existing A exits B and foregrounds A. Supplying a
path can replace A's earlier pages. WeChat also distinguishes rebuilding
a target from resuming it. `noRelaunchIfPathUnchanged` defaults to off.
See [Alipay behavior for a running target](https://raw.githubusercontent.com/AlipayDocs/open-docs/main/mini/api/%E5%BC%80%E6%94%BE%E8%83%BD%E5%8A%9BAPI/%E5%B0%8F%E7%A8%8B%E5%BA%8F%E7%9B%B8%E4%BA%92%E8%B7%B3%E8%BD%AC/my.navigateToMiniProgram.md) and [WeChat navigateToMiniProgram](https://developers.weixin.qq.com/miniprogram/dev/api/navigate/wx.navigateToMiniProgram.html).

WeChat plugin pages use `plugin://alias/publicPage`. Douyin accepts
`alias://page` or `pluginID://page`. Embedding a plugin component and
navigating to a plugin page have different effects. See [Using WeChat plugins](https://developers.weixin.qq.com/miniprogram/dev/framework/plugin/using.html) and [Using Douyin industry plugins](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/industry-plugin/industry-plugin-use).

Alipay limits plugin `my.navigateTo` calls to that plugin's pages.
WeChat's router path bases grant no general cross-app rights. WeChat also
requires the current page to belong to the plugin calling `navigateBack`.
See [Alipay navigateTo](https://raw.githubusercontent.com/AlipayDocs/open-docs/main/mini/api/%E5%9F%BA%E7%A1%80API/%E7%95%8C%E9%9D%A2/%E8%B7%AF%E7%94%B1/my.navigateTo.md), [WeChat Router](https://developers.weixin.qq.com/miniprogram/dev/reference/api/Router) and [WeChat navigateBack](https://developers.weixin.qq.com/miniprogram/dev/api/route/wx.navigateBack.html). The route namespace, visible stack and permission
to return can therefore belong to different parties.

## 5. Queuing consecutive calls

WeChat queues route events and processes them in order. The public
description leaves download scheduling, preloading, cross-app queues and
deduplication unspecified. It provides no automatic cancellation rule for
repeated taps. This review found no equivalent level of detail in the
Alipay and Douyin references. See [WeChat page routing](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/route.html), [Douyin page routing](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/miniapp-framework/logic-layer/page-path) and [Alipay navigateTo](https://raw.githubusercontent.com/AlipayDocs/open-docs/main/mini/api/%E5%9F%BA%E7%A1%80API/%E7%95%8C%E9%9D%A2/%E8%B7%AF%E7%94%B1/my.navigateTo.md).

## 6. SDK decisions

| Date | Decision |
| --- | --- |
| 2026-09-10 | One `push(String route, {String? appId, Object? args})`. An omitted app ID uses the source binding. An unbound host must supply an ID. |
| 2026-09-14 | `push<T extends Object?>` returns `Future<T?>`. It waits for `pop<T>(result)`. Final preparation errors fail the future, splash cancellation returns null and retry preserves the original future. |
| 2026-09-14 | An A component in B binds to A's session and pinned version. Omit the ID to open A. Name B to open B. The surrounding page stays bound to B. |
| 2026-09-15 | Adopt default policies for resumption, back, retention and order within the runtime. |
| 2026-09-16 | Exclude `reLaunch` and implicit stack clearing. Explicit app IDs select independent sessions. |

The SDK supplies the navigator and decides when to show
`splashWidgetBuilder`. The host manages the underlying page stack.
Components require no separate Flutter navigator. The four-method app
contract stays unchanged. See the [framework design](flutter-ddm-mini-app-framework-design.md)
and [confirmed SDK decisions](mini-app-sdk-contract-draft.md#9-confirmed-design-decisions).

## 7. Scope of the evidence

Host support, permissions, base library versions and stack limits can
change. For startup timing, see [opening a page](mini-app-page-opening-flow.md).
For configuration, see [route declarations](mainstream-mini-app-routing.md).

## 8. Applying platform conventions

These defaults reflect the 2026-09-15 comparison and the scope change on
the following day. They describe Flutter choices, with WeChat as the main
reference.

### 8.1 Session reuse

Resume an eligible standalone app within the same host domain, identity
and release environment. Preserve its pinned version even if a download
has completed in the background.

Within one consumer session, share a provider app for a single immutable
release. Keep other consumers and the standalone app independent. They can
share the loaded artifact and creator. Dart library statics still share
isolate state. See [session reuse](mini-app-runtime-reuse-lifecycle-alignment.md).

### 8.2 Back navigation

A successful push creates a page and preserves earlier pages. An A
component in B can pop an eligible top page in its own session. B handles
any event requesting that B close. At an app boundary the SDK delegates
to the host and rejects a pop with no valid destination. See
[SDK navigation](mini-app-sdk-contract-draft.md#4-navigation).

### 8.3 Lifetime

Hide events preserve the option to resume. The host considers idle time,
memory pressure and exit policy when all page, component and operation
references are gone. Orderly eviction closes the app at most once. Forced
termination can skip callbacks.

Aggregate visibility across provider pages and visible component containers
while the host is in the foreground. Hidden mounts keep their resources.
Record app hiding, exit, page removal and session eviction independently.
A covered page still has a pending result. Finish actual page results
before releasing their runtime references.

### 8.4 Request order

1. Commit valid requests in order per navigation domain. A cached C waits
   for an earlier B to commit, fail or cancel. Other domains can proceed.
2. Download and prefetch concurrently. Share duplicate package downloads
   and code loads.
3. Give each push its own navigation, cancellation and result. Repeated
   taps need no automatic merge or replacement.
4. Cancel only the uncommitted request whose source unmounted or whose
   user canceled. Late work cannot open its page. After commit, leaving
   the page follows normal return behavior.
5. Advance the queue on commit, failure or cancellation. Waiting for the
   page result would block subsequent navigation.

### 8.5 Observable results

The public API needs no separate download task. A platform success
callback, `onShow` or splash transition cannot supply Flutter's typed page
result. The [acceptance criteria](mini-app-sdk-contract-draft.md#8-acceptance-criteria)
cover resuming an app with a new page, retaining the app after a return,
preventing unauthorized pops and handling actual host route removal.
