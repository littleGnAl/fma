# Sharing UI across mini apps

Research date 2026-09-07. This comparison uses the official WeChat, Alipay
and Douyin documentation, including the AlipayDocs source repository where
the published pages were inaccessible.

As of 2026-10-28 the four-method MiniApp contract and component consumption
are implemented. See the [SDK guide](../../pkgs/mini_app_sdk/README.md) for
session reuse, version pinning and resource management, and the
[build tool guide](../../pkgs/mini_app_tool/README.md) for the CLI and server.

## 1. What a consumer can reuse

All three platforms expose UI through plugins. A plugin component lets a
consumer embed a provider's UI in its own page. A plugin page exposes a
whole service through navigation. Neither grants arbitrary access to a
running app's widget tree. See [WeChat plugins](https://developers.weixin.qq.com/miniprogram/dev/framework/plugin/), [Alipay plugin overview](https://raw.githubusercontent.com/AlipayDocs/open-docs/main/mini/plugin/%E6%8F%92%E4%BB%B6%E4%BB%8B%E7%BB%8D.md) and [Douyin industry plugins](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/industry-plugin/industry-plugin-intro).

| Mechanism | What the consumer gets | Boundary |
| --- | --- | --- |
| Exported component | A component rendered in a consumer page | Only declared exports |
| Exported page | A full page reached through navigation | Separate route |
| Cross-app navigation | Another app at a target page | The host opens the target |
| Half-screen launch | A target app inside a platform container | Platform controls placement |
| Source or npm dependency | Component or page code compiled into the consumer | Build-time sharing |

Sources include [Using WeChat plugins](https://developers.weixin.qq.com/miniprogram/dev/framework/plugin/using.html), [Using Douyin industry plugins](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/industry-plugin/industry-plugin-use), [WeChat navigateToMiniProgram](https://developers.weixin.qq.com/miniprogram/dev/api/navigate/wx.navigateToMiniProgram.html), [WeChat openEmbeddedMiniProgram](https://developers.weixin.qq.com/miniprogram/dev/api/navigate/wx.openEmbeddedMiniProgram.html) and [Douyin npm support](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/dev-tools/developer-instrument/development-assistance/npm).

## 2. WeChat plugin exports

A plugin has its own source directory. In `plugin.json`, `publicComponents`,
`pages` and `main` declare public components, pages and a JavaScript entry
point. Private file paths confer no access. WeChat hosts the plugin and
downloads and runs it with the consumer. See [WeChat plugin development](https://developers.weixin.qq.com/miniprogram/dev/framework/plugin/development.html) and [WeChat plugins](https://developers.weixin.qq.com/miniprogram/dev/framework/plugin/).

This example assumes the consumer has access to a published plugin.

```json
{
  "publicComponents": {
    "product-card": "components/product-card/index"
  },
  "pages": {
    "product-detail": "pages/product-detail/index"
  },
  "main": "index.js"
}
```

The consumer declares a plugin ID and version in `app.json`.

```json
{
  "plugins": {
    "catalog": {
      "provider": "wxPLUGIN_APPID",
      "version": "1.0.0"
    }
  }
}
```

The consuming page selects a public component in its configuration.

```json
{
  "usingComponents": {
    "product-card": "plugin://catalog/product-card"
  }
}
```

WXML can now render `<product-card />`. To open a full page, navigate to
`plugin://catalog/product-detail`. Add the plugin in the management console
first. Its settings determine whether approval is required. See [Using WeChat plugins](https://developers.weixin.qq.com/miniprogram/dev/framework/plugin/using.html).

Consumers can select among multiple live versions. Plugins expose JavaScript
APIs and use `requireMiniProgram` to reach explicit consumer exports.
Cross-boundary `selectComponent` and node queries are restricted by default.
The documented export mechanisms can expose instance results. Abstract
nodes or generics also let consumers customize a plugin component or page.
This contract leaves thread layout and instance caching unspecified.

## 3. Alipay plugin exports

A plugin is a separately published business module with its own application
context. It can expose multiple components, navigable pages and APIs.
Consumers and plugins have separate data and permissions. See [Alipay plugin overview](https://raw.githubusercontent.com/AlipayDocs/open-docs/main/mini/plugin/%E6%8F%92%E4%BB%B6%E4%BB%8B%E7%BB%8D.md).

In `plugin.json`, `publicComponents` exports components, `publicPages` exports
pages, `pages` lists all pages and `main` specifies the API entry point. The
developer associates the plugin project with an application and uploads it
separately. Plugins can use `requireMiniProgram` and abstract nodes for
explicit communication and UI customization. This study did not verify all
category restrictions, approval paths or download timings. See [Alipay plugin development](https://github.com/AlipayDocs/open-docs/blob/main/mini/plugin/%E6%8F%92%E4%BB%B6%E5%BC%80%E5%8F%91%E4%B8%8E%E5%8F%91%E5%B8%83/%E6%8F%92%E4%BB%B6%E5%BC%80%E5%8F%91.md).

## 4. Douyin industry plugins

Douyin's plugins provide JS APIs, components and pages within a consuming
app. At the time of this study, Douyin supplied these industry services
itself and did not accept third-party providers. See [Douyin industry plugins](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/industry-plugin/industry-plugin-intro).

Consumers set `provider` and `version` in `app.json.plugins`. A fixed
reference names a version and requires another consumer release to upgrade.
A dynamic reference uses `"*"`. Components use `pluginID://componentName`.
Pages use the plugin alias or `pluginID://pageName`. See [Using Douyin industry plugins](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/industry-plugin/industry-plugin-use).

The provider chooses the update model. Category and approval rules limit
eligibility. A consumer that fails the requirements for a new dynamic
release stays on the latest version it qualifies for. See [Douyin plugin eligibility](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/industry-plugin/industry-plugin-apply).

## 5. Containers, source reuse and lifecycle

WeChat's `openEmbeddedMiniProgram` opens another app at half height.
The caller supplies `appId`, `path` and data. The target has its own app
and page lifecycle. Platform rules control access and returning to the
caller. See [WeChat half-screen mini-programs](https://developers.weixin.qq.com/miniprogram/dev/framework/open-ability/openEmbeddedMiniProgram.html) and [WeChat openEmbeddedMiniProgram](https://developers.weixin.qq.com/miniprogram/dev/api/navigate/wx.openEmbeddedMiniProgram.html).

Douyin npm packages export components and pages through build-time
dependencies. Consumers refer to them using `ext://`. This shares code
without granting access to a live app instance or establishing plugin
permission boundaries. See [Douyin npm support](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/dev-tools/developer-instrument/development-assistance/npm) and [Douyin npm features](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/framework/npm).

A component can live in an ordinary consumer page. It has its own events
for attachment, first layout and removal. A count of routes alone cannot
capture all active UI references. See [Using WeChat plugins](https://developers.weixin.qq.com/miniprogram/dev/framework/plugin/using.html) and [Douyin Component](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/framework/custom-component/component).

## 6. Implications for Flutter DDM

The 2026-09-08 proposal removed `MiniAppDefinition` and put `pageFactory`,
`componentFactory`, `onLifecycle` and `close` on `MiniApp`. Both factories
accept arguments. Calling an instance method requires a provider app even
when the consumer never opens a provider page. A separate `MiniAppPlugin`
type was unnecessary. See the [framework design](flutter-ddm-mini-app-framework-design.md).

The design discussion covered six questions.

- **Exports**. Which components and routes are public, and what arguments,
  events and compatibility guarantees do they support?
- **Versions**. Which release of A does B use? Upgrading A must preserve
  the code and resources backing already mounted UI.
- **State**. Does a provider belong to a consumer session, several consumers
  or an independent app? Sharing code alone implies no shared widget state.
- **Permissions and assets**. Resolve assets against the provider version
  and authorize host calls under an explicit identity.
- **Loading and failure**. Handle preparation, placeholders, cancellation
  and failure for components as well as pages.
- **Lifetime**. If B still displays a component from A, closing A's last
  page cannot release the component's bytes or scope. Count all active
  consumers before reclaiming resources.

The last point superseded the earlier page-only cleanup rule. Releasing
references still provides no way to unload a DDM library from the VM.
See [session reuse and lifecycle](mini-app-runtime-reuse-lifecycle-alignment.md)
for the scope decision.
