# 主流小程序路由定义方式调研

> 调研时间：2026-09-02
>
> 范围：微信小程序、支付宝小程序、抖音小程序、百度智能小程序；另列快应用联盟/华为快应用作为差异参照。
>
> 资料口径：仅采用平台官方文档、官方维护的规范与官方 API 文档。文中的“运行时不能新增 route”表示这些平台没有公开的页面路由注册 API；这是根据官方配置要求和公开 API 表面得出的结论，不排除平台内部实现存在私有机制。

## 结论先行

主流小程序的共同模型不是“执行模块后调用 `registerPage(path, factory)` 生成路由表”，而是：

```text
构建/发布前的静态配置
  app.json.pages
  app.json.subPackages[].root + pages[]
  （百度可再配置 routes: path -> page）
             │
             ▼
编译器校验并把页面代码打入主包/分包
             │
             ▼
运行时跳转 API 使用已声明的字符串路径
             │
             ▼
框架加载该路径对应的页面代码；Page(...) 只定义页面行为
```

也就是说，微信、支付宝、抖音和百度都把“有哪些可达页面”放在包内静态配置中。页面 JS 里的 `Page(...)` 是页面实现的注册，不是 route 的来源。百度较特别：它在静态页面清单之上提供可选的 `routes`，显式分离外部访问路径 `path` 与页面源码路径 `page`。快应用的差异更明显：`manifest.json.router.pages` 本身就是显式的 route-to-component 映射表。

## 横向对比

| 平台 | 页面/路由声明 | 首页 | 分包页面完整路径 | 跳转 API 消费的值 | route 的真相源 | 运行时新增页面 route |
|---|---|---|---|---|---|---|
| 微信 | `app.json.pages: string[]` | `entryPagePath`；未配则 `pages[0]` | `root + pages[i]` | 已声明的页面代码包路径 | `pages`、`subPackages[].pages`；`entryPagePath` 只选首页 | 无公开 API |
| 支付宝 | `app.json.pages: string[]` | `pages[0]` | `root + pages[i]` | 已声明的页面路径 | `pages`、`subPackages[].pages` | 无公开 API |
| 抖音/字节 | `app.json.pages: string[]` | `entryPagePath`；未配则 `pages[0]` | `root + pages[i]` | 已声明的页面路径 | `pages`、`subpackages[].pages`；`entryPagePath` 只选首页 | 无公开 API |
| 百度 | `app.json.pages`，另有可选 `routes[{path,page}]` | `pages[0]` | `root + pages[i]` | 启用自定义路由后消费 `path`；否则路径与源码路径相同 | `pages`/`subPackages` 定义页面集合，`routes` 定义可选别名映射 | 无公开 API |
| 快应用/华为 | `manifest.json.router.pages` 对象，页面项含 `component`、可选 `path` | `router.entry` | route 仍由 `router.pages` 声明；`subpackages` 主要定义资源分包 | manifest 中配置的页面 `path`/名称或 URI | `manifest.json.router` | 无公开 API |

## 1. 微信小程序

### 声明文件与格式

根目录 `app.json` 的 `pages` 是主包页面清单。每一项是包含文件名但不包含扩展名的页面路径；框架据此寻找同路径的 `.json`、`.js`、`.wxml`、`.wxss`。官方还明确说明，新增或减少页面都必须修改 `pages`。[微信：app.json 全局配置](https://developers.weixin.qq.com/miniprogram/dev/reference/configuration/app.html#pages)

```json
{
  "pages": [
    "pages/index/index",
    "pages/detail/detail"
  ],
  "entryPagePath": "pages/index/index"
}
```

`app.json` 因而不只是“校验页面代码注册结果”：它决定编译器和运行时认可的页面集合。

### 首页规则

`entryPagePath` 可指定默认启动首页；不填写时使用 `pages` 第一项，且 `entryPagePath` 不支持携带 query。[微信：entryPagePath](https://developers.weixin.qq.com/miniprogram/dev/reference/configuration/app.html#entryPagePath)

外部场景可以把用户直接带到其他已声明页面，但这不改变配置层面对“默认首页”的定义。

### 分包路由

分包通过 `app.json.subPackages` 声明（也兼容字段名 `subpackages`）。每项的 `root` 是分包根目录，`pages` 是相对于该根目录的页面路径，所以页面的完整代码包路径是二者拼接，例如 `packageA/pages/detail/detail`。`tabBar` 页面必须在主包。[微信：分包加载](https://developers.weixin.qq.com/miniprogram/dev/framework/subpackages/basic.html)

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

分包不会引入另一套路由注册协议；它只是把静态声明的页面按包组织。

### 跳转 API 如何引用 route

- `wx.navigateTo({url})` 和 `wx.redirectTo({url})` 使用应用内非 `tabBar` 页面的代码包路径，可在 `?` 后带 query。[微信：wx.navigateTo](https://developers.weixin.qq.com/miniprogram/dev/api/route/wx.navigateTo.html)、[微信：wx.redirectTo](https://developers.weixin.qq.com/miniprogram/dev/api/route/wx.redirectTo.html)
- `wx.switchTab({url})` 只能引用 `app.json.tabBar` 已声明的页面，且路径后不能带参数。[微信：wx.switchTab](https://developers.weixin.qq.com/miniprogram/dev/api/route/wx.switchTab.html)
- `wx.reLaunch({url})` 可打开应用内任意已声明页面；非 tab 页面路径可带参数。[微信：wx.reLaunch](https://developers.weixin.qq.com/miniprogram/dev/api/route/wx.reLaunch.html)

### 配置与代码注册谁是真相源

页面代码中的 `Page(Object)` 用于定义数据、生命周期和事件处理；每个页面需要在其 JS 文件中调用它，但 `Page` 参数没有 route/path 字段。[微信：页面注册](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/page.html)、[微信：Page](https://developers.weixin.qq.com/miniprogram/dev/reference/api/Page.html)

因此应区分：

- `app.json.pages` / `subPackages[].pages`：定义 route 对应的页面是否存在，是页面集合的真相源。
- 页面 JS 的 `Page(...)`：注册这个已声明页面的实现。

微信没有公开 API 在代码包运行后增加一个新的页面路径。容易误解的 `wx.router.addRouteBuilder` 只是在 Skyline 下登记页面转场动画 builder，并不会创建页面 route。[微信：Skyline 自定义路由](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/skyline/custom-route.html)

## 2. 支付宝小程序

### 声明文件与格式

支付宝原生 DSL 同样使用根目录 `app.json.pages`。数组元素是不带扩展名的页面路径，框架加载同名 `.json`、`.js`、`.axml`、`.acss`；官方说明增加或删除页面要修改 `pages`。[支付宝：app.json 全局配置](https://pds.alipay.com/docs/miniprogram/mpdev/framework_app_global-configuration)

```json
{
  "pages": [
    "pages/index/index",
    "pages/detail/detail"
  ]
}
```

### 首页规则

`pages` 第一项是小程序首页。[支付宝：app.json 的 pages](https://pds.alipay.com/docs/miniprogram/mpdev/framework_app_global-configuration#pages)

### 分包路由

分包由 `app.json.subPackages` 定义；每项包含 `root` 和相对于根目录的 `pages`。例如 `root: "packageA"` 与 `pages: ["pages/page1"]` 对应完整页面路径 `packageA/pages/page1`。启动页和 `tabBar` 页面必须留在主包。[支付宝：分包加载](https://miniprogram.alipay.com/docs/miniprogram/mpdev/basic_capabilities_subpackage_loading)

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

### 跳转 API 如何引用 route

- `my.navigateTo`、`my.redirectTo` 的 `url` 指向应用内非 `tabBar` 页面，可拼接 query。[支付宝：my.navigateTo](https://idocs.alipay.com/miniprogram/miniprogram/mpdev/api_ui_route_navigateto)、[支付宝：my.redirectTo](https://idocs.alipay.com/miniprogram/miniprogram/mpdev/api_ui_route_redirectto)
- `my.switchTab` 只能跳到 `app.json.tabBar` 中定义的页面，路径后不能带参数。[支付宝：my.switchTab](https://miniprogram.alipay.com/docs-demo/miniprogram_demo/mpdev/api_ui_route_switchtab)
- `my.reLaunch` 打开应用内页面；官方错误处理明确要求，无法解析 route 时应将页面路径加入 `app.json.pages`。[支付宝：my.reLaunch](https://idocs.alipay.com/miniprogram/miniprogram/mpdev/api_ui_route_relaunch)

### 配置与代码注册谁是真相源

`Page(object)` 定义页面数据、事件和生命周期；页面实例的 `route` 是只读值，并对应 `app.json` 中配置的路径。[支付宝：页面机制](https://miniprogram.alipay.com/docs/miniprogram/mpdev/framework_page_page-mechanism)

所以支付宝也属于“静态配置定义可达页面，`Page()` 实现页面”的模型。官方公开能力中没有运行时新增页面 route 的接口；未声明页面时，解决方式是修改 `app.json.pages` 后重新构建代码包，而不是动态注册。

## 3. 抖音小程序（字节）

### 声明文件与格式

根目录 `app.json` 是全局配置文件，必填的 `pages: string[]` 配置页面路径。官方教程进一步说明，页面目录可以灵活组织，但必须和 `app.json.pages` 对应；`pages` 描述的是小程序所有页面，使客户端能够识别页面文件目录。[抖音：小程序配置](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/framework/general-configuration)、[抖音：小程序代码构成](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/beginner/todo-list-app-dev)

```json
{
  "entryPagePath": "pages/index/index",
  "pages": [
    "pages/index/index",
    "pages/detail/detail"
  ]
}
```

### 首页规则

抖音支持 `entryPagePath` 指定默认启动首页，且不允许附带路径参数；未配置时默认为 `pages` 第一项。[抖音：entryPagePath 与 pages](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/framework/general-configuration#entryPagePath)

### 分包路由

`app.json.subpackages` 声明分包结构（也支持字段名 `subPackages`）。每项的 `root` 是分包根目录，`pages` 是相对于分包根目录的路径；主包仍使用最外层 `pages`。`tabBar` 页面必须在主包。[抖音：普通分包](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/basic-ability/subpackages/basic)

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

完整分包页面路径同样是 `root + 相对 pages 项`，例如 `packageA/pages/pageOne`。

### 跳转 API 如何引用 route

`tt.navigateTo({url})` 的 `url` 是应用内非 `tabBar` 页面路径，可带 `?query`。官方错误码明确包含“页面未在 `app.json` 中配置”，这直接说明跳转 API 不能把任意字符串即时变成页面。[抖音：tt.navigateTo](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/api/navigation/tt-navigate-to)

`switchTab`、`redirectTo`、`reLaunch` 等路由方式同样围绕页面栈操作；`switchTab` 用于 tab 页，普通打开用于非 tab 页。[抖音：页面路由](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/miniapp-framework/logic-layer/page-path)

### 配置与代码注册谁是真相源

`app.json.pages` 与 `subpackages[].pages` 决定页面集合和打包结构；页面 JS 的 `Page(...)` 定义页面逻辑。结合 `navigateTo` 对“未在 app.json 配置”的明确报错，可确认公开模型中配置是 route 真相源，不是 `Page()` 在运行时下发 route。平台没有公开的运行时新增页面 route API。

## 4. 百度智能小程序

百度整体继承了 `app.json.pages + subPackages` 模型，但提供可选的“自定义路由”层，是本次比较中最值得注意的例外。

### 页面清单与首页

`app.json.pages` 是页面源码路径数组；每项为“路径 + 文件名”，不带扩展名。默认第一项为首页，新增或减少页面要修改 `pages`。[百度：配置 app.json](https://smartprogram.baidu.com/docs/develop/framework/process/#pages)

```json
{
  "pages": [
    "pages/home/index",
    "pages/list/index"
  ]
}
```

### 可选的 `routes: path → page`

百度支持在 `app.json` 中增加：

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

这里：

- `page` 是页面源码文件路径，仍须属于 `pages` 或分包页面集合。
- `path` 是对外访问和导航使用的路由路径。
- 若 `routes` 找不到某个 `path`，框架使用隐式规则 `path == page`，再按该源码路径寻找页面文件。

官方把这一能力定义为“通过配置化方式，由开发者指定访问路径与页面映射关系”，目的包括在源码目录重构、页面移入分包时保持外部路径稳定。[百度：自定义路由](https://smartprogram.baidu.com/docs/develop/framework/app_service_customroute/)、[百度：routes 字段](https://smartprogram.baidu.com/docs/develop/framework/process/#routes)

因此百度不是“双重运行时真相源”，而是两个静态层次：

```text
pages / subPackages.pages  →  页面源码集合（page）
routes                     →  可选公共路径映射（path → page）
```

### 分包路由

`app.json.subPackages` 每项使用 `root` 与相对的 `pages`；完整源码路径为拼接结果。首页的 tab 页面必须在主包。[百度：普通分包](https://smartprogram.baidu.com/docs/develop/framework/subpackages/)

启用自定义路由后，`subPackages[].pages` 仍填写源码相对路径 `page`，而跳转 API 填 `routes[].path`。这正是百度官方文档刻意区分的两个概念。

### 跳转 API 如何引用 route

默认模式下，`swan.navigateTo({url})` 使用非 `tabBar` 页面路径，可带 query。[百度：swan.navigateTo](https://smartprogram.baidu.com/docs/develop/api/show/tab_swan-navigateTo/)

启用自定义路由后：

- `navigateTo`、`redirectTo`、`switchTab`、`reLaunch` 的 `url` 使用 `routes[].path`；通常在前面加 `/` 表示项目根路径。
- `navigator` 组件、分享路径、打开小程序 scheme 也使用 `path`。
- `app.json.pages`、`subPackages[].pages` 和 `tabBar[].pagePath` 仍使用源码路径 `page`。

上述划分由官方自定义路由文档逐项定义。[百度：自定义路由的接口含义](https://smartprogram.baidu.com/docs/develop/framework/app_service_customroute/#%E4%B8%8E%E8%B7%AF%E7%94%B1%E6%9C%89%E5%85%B3%E7%9A%84%E6%8E%A5%E5%8F%A3%E8%AF%B4%E6%98%8E)

### 配置与代码注册谁是真相源

百度的 `routes` 仍位于包内 `app.json`，不是服务端运行时下发，也不是页面脚本动态注册。页面集合由 `pages/subPackages` 决定，公共路径别名由可选 `routes` 决定。官方没有运行时追加 `routes` 或新增页面的公开 API。

## 5. 差异参照：快应用联盟规范与华为快应用

华为快应用基于快应用行业标准。与前四种小程序的“页面路径数组”相比，它把路由映射更显式地放进 `manifest.json`。[华为：快应用基于行业标准](https://developer.huawei.com/consumer/cn/quickApp/)、[快应用联盟：manifest 文件](https://doc.quickapp.cn/framework/manifest.html)

### manifest 的显式映射模型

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

- `router.entry` 是首页的页面名称。
- `router.pages` 是对象，key 是页面名称。
- `component` 指向同页面目录中的 `.ux` 主组件名。
- 可选 `path` 是页面访问路径，缺省为 `/<页面名称>`，并且必须唯一。
- 未配置到 `router.pages` 的 UX 页面不会参与编译打包。

这些规则意味着 `manifest.json.router` 同时承担页面清单、首页选择和 route-to-component 映射，是更接近传统显式路由表的设计。[快应用联盟：router 与 router.pages](https://doc.quickapp.cn/framework/manifest.html#router)

### 跳转与分包

`router.push({uri})` / `router.replace({uri})` 跳转到已配置页面。`uri` 可以是 `/about` 这样的应用内 path、`About` 这样的页面名称，或完整 URI；`/` 优先打开 path 为 `/` 的页面，否则打开首页。[华为：页面路由 API](https://developer.huawei.com/consumer/cn/doc/quickApp-References/quickapp-api-router-0000001073326953)、[快应用联盟：router](https://doc.quickapp.cn/features/system/router.html)

快应用分包由 `manifest.json.subpackages` 的 `name/resource` 定义资源根目录；页面 route 仍统一登记在 `router.pages` 中。华为文档建议首页放在基础包，否则首次启动可能失败。[华为：快应用分包加载](https://developer.huawei.com/consumer/cn/doc/quickApp-Guides/quickapp-subpackage-guide-0000001126790461)

因此快应用仍是静态 manifest 真相源，也没有公开的运行时页面 route 注册接口；但它的 manifest 确实比微信系 `pages[]` 更直接地表达了 `path → component`。

## 对当前框架设计的启示

如果目标是对齐主流小程序，可把概念分成三层，避免 `manifest.routes` 与 `registerPage(path, factory)` 成为两个平级真相源：

| 层 | 主流平台对应物 | 建议职责 |
|---|---|---|
| 页面清单 | `pages`、`subPackages[].pages` | 静态定义可构建、可加载的页面以及所属 module/package |
| 公共路由映射（可选） | 百度 `routes.path → page`、快应用 `router.pages[].path` | 稳定对外 URL，并把 URL 映射到页面/module；若不需要别名可省略 |
| 页面实现 | `Page(...)` 或 UX component | 提供生命周期、状态、渲染 factory；不决定新 route |

据此，可以有三种自洽方向：

1. **对齐微信/支付宝/抖音模型**：manifest 静态声明所有页面及分包归属，bytecode 只为已声明页面提供 factory；加载时核对实现完整性。
2. **对齐百度/快应用显式映射模型**：manifest 持有真正被消费的 `route path → module/page` 映射；运行时先据 path 选择并加载 module，再从模块取得页面实现。
3. **Flutter DDM 动态应用模型**：manifest 只负责包身份、payload 完整性和 runtime 兼容；DDM 入口返回 App 创建函数，每个新 session 创建 `MiniApp`，由 `pageFactory(route, args: ...)` 和 `componentFactory(route, args: ...)` 解析页面与共享组件，并承载应用状态和生命周期。宿主管理运行版本、页面栈与组件引用。2026-09-08 已移除公共 Definition / Config，不再要求独立 routes 列表；默认入口暂建议沿用 MVP 显式 path 要求，分包定位另定，见框架设计第 7 节。

本项目选择第三种。它不是传统小程序的路由模型，也不再保留 `manifest.routes` 与 `registerPage(path, factory)` 两个平级真相源。需要从主流方案借鉴的是页面栈、生命周期、版本治理和按需包准备，而不是强行把 route 搬回 manifest。

## 官方来源索引

- 微信：[全局配置](https://developers.weixin.qq.com/miniprogram/dev/reference/configuration/app.html)、[分包](https://developers.weixin.qq.com/miniprogram/dev/framework/subpackages/basic.html)、[页面注册](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/page.html)、[路由 API](https://developers.weixin.qq.com/miniprogram/dev/api/route/wx.navigateTo.html)
- 支付宝：[全局配置](https://pds.alipay.com/docs/miniprogram/mpdev/framework_app_global-configuration)、[分包](https://miniprogram.alipay.com/docs/miniprogram/mpdev/basic_capabilities_subpackage_loading)、[页面机制](https://miniprogram.alipay.com/docs/miniprogram/mpdev/framework_page_page-mechanism)、[路由 API](https://idocs.alipay.com/miniprogram/miniprogram/mpdev/api_ui_route_navigateto)
- 抖音：[全局配置](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/framework/general-configuration)、[普通分包](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/basic-ability/subpackages/basic)、[tt.navigateTo](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/api/navigation/tt-navigate-to)
- 百度：[app.json](https://smartprogram.baidu.com/docs/develop/framework/process/)、[自定义路由](https://smartprogram.baidu.com/docs/develop/framework/app_service_customroute/)、[普通分包](https://smartprogram.baidu.com/docs/develop/framework/subpackages/)、[swan.navigateTo](https://smartprogram.baidu.com/docs/develop/api/show/tab_swan-navigateTo/)
- 快应用/华为：[快应用 manifest 规范](https://doc.quickapp.cn/framework/manifest.html)、[快应用 router API](https://doc.quickapp.cn/features/system/router.html)、[华为页面路由](https://developer.huawei.com/consumer/cn/doc/quickApp-References/quickapp-api-router-0000001073326953)、[华为分包加载](https://developer.huawei.com/consumer/cn/doc/quickApp-Guides/quickapp-subpackage-guide-0000001126790461)
