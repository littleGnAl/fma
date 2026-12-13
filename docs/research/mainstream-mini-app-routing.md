# How mini app platforms declare routes

Research date 2026-09-02. This study compares official configuration and
public APIs. No platform in this comparison documents a public API for
adding page routes after startup. Private mechanisms are outside its scope.

## Common flow

```text
Declare pages before building
  app.json.pages
  app.json.subPackages[].root + pages[]
  optional Baidu routes: path -> page
             |
             v
Validate and package the page in the main package or a subpackage
             |
             v
Navigate to a declared string path
             |
             v
Load the page code and use Page(...) to define its behavior
```

| Platform | Declaration | Default page | Navigation target |
| --- | --- | --- | --- |
| WeChat | `pages` and `subPackages[].pages` | `entryPagePath` or `pages[0]` | Package path |
| Alipay | `pages` and `subPackages[].pages` | `pages[0]` | Page path |
| Douyin | `pages` and `subpackages[].pages` | `entryPagePath` or `pages[0]` | Page path |
| Baidu | `pages` and `subPackages` with optional `routes` | `pages[0]` | Public alias or source path |
| Quick App / Huawei | `manifest.json.router.pages` | `router.entry` | Configured path, name or URI |

The first four platforms combine a subpackage root with a relative page
path. Quick App declares all routes together and groups resources separately.

## 1. WeChat

The root `app.json` lists extensionless main-package paths in `pages`.
For each path the framework locates matching `.json`, `.js`, `.wxml` and
`.wxss` files. Adding or removing a page requires a configuration change.
See [WeChat app.json](https://developers.weixin.qq.com/miniprogram/dev/reference/configuration/app.html#pages) and [WeChat global configuration](https://developers.weixin.qq.com/miniprogram/dev/reference/configuration/app.html).

```json
{
  "pages": [
    "pages/index/index",
    "pages/detail/detail"
  ],
  "entryPagePath": "pages/index/index"
}
```

`entryPagePath` selects the default page and accepts no query. Without it,
the first page wins. External entry points can target other declared pages.
See [WeChat entryPagePath](https://developers.weixin.qq.com/miniprogram/dev/reference/configuration/app.html#entryPagePath).

`subPackages` also accepts the spelling `subpackages`. Each entry has a
`root` and relative `pages`. Together they identify a path such as
`packageA/pages/detail/detail`. Tab pages must stay in the main package.
See [WeChat subpackages](https://developers.weixin.qq.com/miniprogram/dev/framework/subpackages/basic.html).

```json
{
  "pages": ["pages/index/index"],
  "subPackages": [
    {
      "root": "packageA",
      "pages": ["pages/detail/detail"]
    }
  ]
}
```

- [WeChat wx.navigateTo](https://developers.weixin.qq.com/miniprogram/dev/api/route/wx.navigateTo.html) and [WeChat wx.redirectTo](https://developers.weixin.qq.com/miniprogram/dev/api/route/wx.redirectTo.html) open non-tab pages and accept a query.
- [WeChat wx.switchTab](https://developers.weixin.qq.com/miniprogram/dev/api/route/wx.switchTab.html) selects a configured tab and disallows parameters.
- [WeChat wx.reLaunch](https://developers.weixin.qq.com/miniprogram/dev/api/route/wx.reLaunch.html) can open any declared page. Only non-tab pages accept parameters.

The page's JavaScript calls `Page(Object)` to define data, lifecycle and
handlers. The object has no path field. `wx.router.addRouteBuilder`
registers a Skyline transition animation. It leaves the page list intact.
See [WeChat page registration](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/page.html), [WeChat Page](https://developers.weixin.qq.com/miniprogram/dev/reference/api/Page.html) and [WeChat Skyline custom routes](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/skyline/custom-route.html).

## 2. Alipay

Alipay's native DSL resolves extensionless `app.json.pages` entries to
`.json`, `.js`, `.axml` and `.acss` files. The first page is the home page.
See [Alipay app.json](https://pds.alipay.com/docs/miniprogram/mpdev/framework_app_global-configuration) and [Alipay pages](https://pds.alipay.com/docs/miniprogram/mpdev/framework_app_global-configuration#pages).

```json
{
  "pages": [
    "pages/index/index",
    "pages/detail/detail"
  ]
}
```

A `root` of `packageA` and relative entry `pages/page1` resolve to
`packageA/pages/page1`. The startup page and all tabs stay in the main
package. See [Alipay/IAP subpackages](https://miniprogram.alipay.com/docs/miniprogram/mpdev/basic_capabilities_subpackage_loading).

```json
{
  "pages": ["pages/index"],
  "subPackages": [
    {
      "root": "packageA",
      "pages": ["pages/page1", "pages/page2"]
    }
  ]
}
```

- [Alipay my.navigateTo](https://idocs.alipay.com/miniprogram/miniprogram/mpdev/api_ui_route_navigateto) and [Alipay my.redirectTo](https://idocs.alipay.com/miniprogram/miniprogram/mpdev/api_ui_route_redirectto) accept a non-tab page URL with an optional query.
- [Alipay my.switchTab](https://miniprogram.alipay.com/docs-demo/miniprogram_demo/mpdev/api_ui_route_switchtab) accepts a configured tab without parameters.
- [Alipay my.reLaunch](https://idocs.alipay.com/miniprogram/miniprogram/mpdev/api_ui_route_relaunch) directs developers to add an unresolved page to `app.json.pages`.

`Page(object)` supplies state, events and lifecycle. Its read-only `route`
comes from configuration. Adding a route requires a rebuild. See [Alipay page model](https://miniprogram.alipay.com/docs/miniprogram/mpdev/framework_page_page-mechanism).

## 3. Douyin

A required `pages: string[]` in `app.json` matches the page directories.
Projects can choose their directory layout. See [Douyin app.json](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/framework/general-configuration) and [Douyin source layout](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/beginner/todo-list-app-dev).

```json
{
  "entryPagePath": "pages/index/index",
  "pages": [
    "pages/index/index",
    "pages/detail/detail"
  ]
}
```

`entryPagePath` takes no parameters and defaults to the first page.
See [Douyin entryPagePath and pages](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/framework/general-configuration#entryPagePath). Both `subpackages` and `subPackages` are supported. The outer
`pages` lists the main package, including all tab pages. Each subpackage
root combines with its relative entries to form paths such as
`packageA/pages/pageOne`. See [Douyin regular subpackages](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/basic-ability/subpackages/basic).

```json
{
  "pages": ["pages/index", "pages/logs"],
  "subpackages": [
    {
      "root": "packageA",
      "pages": ["pages/pageOne", "pages/pageTwo"]
    }
  ]
}
```

[Douyin tt.navigateTo](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/api/navigation/tt-navigate-to) accepts a non-tab path with an optional query and reports an error for
a page missing from `app.json`. `switchTab`, `redirectTo` and `reLaunch`
operate on the declared pages and their stack. `Page(...)` supplies the
logic. See [Douyin page routing](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/miniapp-framework/logic-layer/page-path).

## 4. Baidu Smart Programs

Baidu lists source paths without extensions and defaults to the first entry.
See [Baidu app.json](https://smartprogram.baidu.com/docs/develop/framework/process/#pages) and [Baidu global configuration](https://smartprogram.baidu.com/docs/develop/framework/process/).

```json
{
  "pages": [
    "pages/home/index",
    "pages/list/index"
  ]
}
```

An optional `routes` array adds public aliases.

```json
{
  "pages": [
    "pages/home/index",
    "pages/list/index"
  ],
  "routes": [
    {
      "path": "home",
      "page": "pages/home/index"
    },
    {
      "path": "list",
      "page": "pages/list/index"
    }
  ]
}
```

A `page` must exist in the main or subpackage page list. Navigation uses
`path`. When there is no matching alias, the framework assumes
`path == page`. Aliases keep external URLs stable through source moves and
subpackage changes. See [Baidu custom routes](https://smartprogram.baidu.com/docs/develop/framework/app_service_customroute/) and [Baidu routes](https://smartprogram.baidu.com/docs/develop/framework/process/#routes).

```text
pages / subPackages.pages  -> source files (page)
routes                     -> optional public mapping (path -> page)
```

Subpackages combine `root` with relative source paths. Home tabs remain in
the main package. See [Baidu subpackages](https://smartprogram.baidu.com/docs/develop/framework/subpackages/).

By default [Baidu swan.navigateTo](https://smartprogram.baidu.com/docs/develop/api/show/tab_swan-navigateTo/) accepts a non-tab page URL with an optional query. With
custom routes enabled, `navigateTo`, `redirectTo`, `switchTab`, `reLaunch`,
the `navigator` component, sharing and launch schemes use `path`, usually
prefixed with `/`. Configuration still uses source paths in `pages`,
`subPackages[].pages` and `tabBar[].pagePath`. Both the page list and alias
map ship with the package. See [Baidu route API semantics](https://smartprogram.baidu.com/docs/develop/framework/app_service_customroute/#%E4%B8%8E%E8%B7%AF%E7%94%B1%E6%9C%89%E5%85%B3%E7%9A%84%E6%8E%A5%E5%8F%A3%E8%AF%B4%E6%98%8E).

## 5. Quick App and Huawei

Huawei follows the Quick App standard. The manifest directly maps page
names to components. See [Huawei Quick App standards](https://developer.huawei.com/consumer/cn/quickApp/) and [Quick App manifest](https://doc.quickapp.cn/framework/manifest.html).

```json
{
  "router": {
    "entry": "Demo",
    "pages": {
      "Demo": {
        "component": "index",
        "path": "/"
      },
      "DemoDetail": {
        "component": "index",
        "path": "/detail"
      }
    }
  }
}
```

`router.entry` names the home page. Each `router.pages` key is a page
name. Its `component` names the main `.ux` component in that directory.
An optional unique `path` defaults to `/<page-name>`. Undeclared UX pages
are excluded from compilation. See [Quick App router.pages](https://doc.quickapp.cn/framework/manifest.html#router).

`router.push({uri})` and `router.replace({uri})` accept a path such as
`/about`, a name such as `About` or a full URI. The root `/` resolves to a
page with that path first, then to the home page. See [Huawei page routing](https://developer.huawei.com/consumer/cn/doc/quickApp-References/quickapp-api-router-0000001073326953) and [Quick App router](https://doc.quickapp.cn/features/system/router.html).

`manifest.json.subpackages` groups resources using `name` and `resource`.
Routes stay in `router.pages`. Huawei recommends keeping the home page in
the base package to avoid failures on first launch. See [Huawei subpackages](https://developer.huawei.com/consumer/cn/doc/quickApp-Guides/quickapp-subpackage-guide-0000001126790461).

## Implications for Flutter DDM

Page inventory, public aliases and page implementation serve different
purposes. The project considered three ways to assign responsibility.

1. Declare every page and package in the manifest. Let bytecode supply
   factories for those pages and check completeness at load time.
2. Map public paths to pages and modules in the manifest. Use the path to
   load the right module, then request the page implementation.
3. Use the manifest for identity, payload integrity and runtime
   compatibility. Have the DDM entry return a creator for each `MiniApp`
   session. Resolve pages and shared components through
   `pageFactory(route, args: ...)` and `componentFactory(route, args: ...)`.
   The host owns versions, the stack and component references.

The project chose option 3. On 2026-09-08 the design removed the public
Definition and Config types and the separate route list. At the time,
the MVP required an explicit path and deferred subpackage lookup. See the
[framework design](flutter-ddm-mini-app-framework-design.md). Platform
precedents still inform stack behavior, lifecycle, updates and on-demand
preparation.
