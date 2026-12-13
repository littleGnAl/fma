# Session reuse, retention and shared component lifecycles

Reviewed on 2026-09-15 and updated on 2026-10-28. This comparison uses
WeChat as its main reference and checks Douyin and mainland Alipay against
their official documentation. The Alipay sources come from AlipayDocs.

On 2026-09-16 the project excluded `reLaunch` and implicit stack clearing
from scope. The [SDK contract draft](mini-app-sdk-contract-draft.md)
records the decisions. Use the [SDK guide](../../pkgs/mini_app_sdk/README.md)
and [tool guide](../../pkgs/mini_app_tool/README.md) for current behavior.

## 1. Reusing a live app

All three platforms describe returning from the background as a warm start
while the runtime survives. A cold start initializes the app again. Alipay
explicitly fires `onShow` without repeating `onLaunch` on a warm start.
See [WeChat runtime lifecycle](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/operating-mechanism.html), [WeChat App](https://developers.weixin.qq.com/miniprogram/dev/reference/api/App.html), [Douyin runtime](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/runtime) and [Alipay runtime](https://raw.githubusercontent.com/AlipayDocs/open-docs/main/mini/framework/%E5%B0%8F%E7%A8%8B%E5%BA%8F%E8%BF%90%E8%A1%8C%E6%9C%BA%E5%88%B6.md).

| State | Platform behavior | Project interpretation |
| --- | --- | --- |
| Live session | Resume without initialization | Reuse the app and its state |
| Reclaimed session | Cold start | Create a new app and session |
| Cached package only | Package available locally | Cold start without downloading if the package is usable |

WeChat's `getApp()` and Douyin's shared app object apply within a running
mini app. Neither guarantees a single host-wide object across accounts,
releases and plugins. See [WeChat getApp](https://developers.weixin.qq.com/miniprogram/dev/reference/api/getApp.html) and [Douyin App](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/miniapp-framework/logic-layer/start-app).

## 2. Handling the entry page

WeChat normally resumes the previous view on a warm entry without `path`.
With a path, `autoReLaunch` recreates the target page. Both `reLaunch` and
`autoReLaunch` destroy pages while AppService and JavaScript globals survive.
See [WeChat runtime lifecycle](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/operating-mechanism.html) and [WeChat page routing](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/route.html).

Alipay passes fresh scheme or QR parameters to `onShow`. In an A → B → A
sequence, returning to an existing A can clear A's old pages when a path is
supplied. See [Alipay App](https://raw.githubusercontent.com/AlipayDocs/open-docs/main/mini/framework/%E5%B0%8F%E7%A8%8B%E5%BA%8F%E5%85%A8%E5%B1%80%E9%85%8D%E7%BD%AE/app.js%20%E6%B3%A8%E5%86%8C%E5%B0%8F%E7%A8%8B%E5%BA%8F.md) and [Alipay navigateToMiniProgram](https://github.com/AlipayDocs/open-docs/blob/main/mini/api/%E5%BC%80%E6%94%BE%E8%83%BD%E5%8A%9BAPI/%E5%B0%8F%E7%A8%8B%E5%BA%8F%E7%9B%B8%E4%BA%92%E8%B7%B3%E8%BD%AC/my.navigateToMiniProgram.md).

WeChat may start from an older cache while preparing an update for a later
cold start or explicit restart. See [WeChat updates](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/update-mechanism.html). Here, a warm session retains its
version, factories and resources. Version selection runs when creating a
new session. The project handles page pushes, explicit same-app IDs and
root-page returns separately. See decisions B1 and B2 in the
[SDK draft](mini-app-sdk-contract-draft.md).

## 3. Hiding and reclaiming an app

Closing the UI normally backgrounds the app. The host can reclaim it later
under memory pressure or after an idle interval. At the time of review,
WeChat described suspension after roughly five seconds and possible removal
after 30 minutes. Douyin and Alipay documented five-minute intervals.
Those policies vary by host. Flutter DDM does not automatically provide
WeChat's JavaScript suspension behavior. See [WeChat runtime lifecycle](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/operating-mechanism.html), [Douyin runtime](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/runtime), [Alipay runtime](https://raw.githubusercontent.com/AlipayDocs/open-docs/main/mini/framework/%E5%B0%8F%E7%A8%8B%E5%BA%8F%E8%BF%90%E8%A1%8C%E6%9C%BA%E5%88%B6.md) and [Alipay App](https://raw.githubusercontent.com/AlipayDocs/open-docs/main/mini/framework/%E5%B0%8F%E7%A8%8B%E5%BA%8F%E5%85%A8%E5%B1%80%E9%85%8D%E7%BD%AE/app.js%20%E6%B3%A8%E5%86%8C%E5%B0%8F%E7%A8%8B%E5%BA%8F.md).

`onHide` signals a transition into the background. A system kill can skip
even WeChat's `onSaveExitState`. Persist important changes while running.
The system may terminate the process before `MiniApp.close()` runs or
completes. See [WeChat App](https://developers.weixin.qq.com/miniprogram/dev/reference/api/App.html).

For this project the runtime owns these decisions.

- Send a hide event when the UI disappears. Keep the app and its in-memory
  state when appropriate for warm resumption.
- During orderly eviction, finish outstanding pages and operations, call
  `close()` and release references belonging to that session.
- Treat zero references as eligibility for collection. The host manages
  idle time, memory budgets and eviction internally.
- Hidden pages still hold resources. Keep resources that other components
  or consumers need.
- Manage live memory, installed package files and persistent user data
  separately. Ending a session need not purge the disk cache.

No manual active/inactive or reference-counting API is required.

## 4. Scoping the provider app

WeChat plugins run with a consumer, expose components, pages and JavaScript
APIs, and communicate through explicit exports ([WeChat plugins](https://developers.weixin.qq.com/miniprogram/dev/framework/plugin/), [WeChat plugin development](https://developers.weixin.qq.com/miniprogram/dev/framework/plugin/development.html)). Alipay plugins
have an isolated business context and their own release cycle ([Alipay plugin overview](https://raw.githubusercontent.com/AlipayDocs/open-docs/main/mini/plugin/%E6%8F%92%E4%BB%B6%E4%BB%8B%E7%BB%8D.md)).
Douyin's industry plugins provide platform services within a consumer
([Douyin industry plugins](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/industry-plugin/industry-plugin-intro)).

The project exposes embeddable UI and pages on `MiniApp.componentFactory`
and `MiniApp.pageFactory`. The following scope rules adapt those platform
boundaries to this contract.

1. Opening A independently reuses a live standalone A session.
2. When B consumes A's components, scope the provider to B's session and
   A's immutable release. Multiple components can use that provider app.
   Each one mounts its own widget and state.
3. Separate consumers and standalone A keep independent business state.
   Share data through explicit services or communication.
4. Navigation from an A component resolves in its A session by default,
   even when B hosts the component.

The cache key is a project choice. See the
[UI comparison](mini-app-cross-app-ui-reuse.md) and
[framework design](flutter-ddm-mini-app-framework-design.md).

## 5. Visibility and mounting

WeChat distinguishes component creation, attachment and removal from
`pageLifetimes.show/hide`. The latter tracks the containing page. Scrolling
a component out of view does not detach it. See [WeChat component lifecycle](https://developers.weixin.qq.com/miniprogram/dev/framework/custom-component/lifetimes.html).

WeChat does not specify how to combine events for an extra provider app.
For the four-method contract, the runtime can aggregate events per provider
session as follows.

- Use the host's foreground state and the framework's visible pages and
  component containers. Ignore build counts and pixel visibility.
- Send one show event on transition from zero visible containers to one.
  Send hide only when the last one disappears.
- Track references separately. Hidden mounted components retain resources.
  Pending preparation alone contributes no visible UI.
- Evaluate replacements after the route change commits to avoid an
  artificial hide/show cycle.

## 6. Limits of the comparison

The shared observations support resuming live sessions, recreating evicted
apps, handling entry pages separately and keeping plugins isolated.
Retention times, stack restoration, callback delivery on termination,
provider identity and visibility aggregation depend on the implementation.
