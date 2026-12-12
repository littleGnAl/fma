# 主流小程序的导航接口与运行时契约

> 调研时间：2026-09-10
> 本项目状态更新：2026-10-28
>
> 范围：微信、支付宝、抖音；聚焦导航目标、调用结果、宿主接入、页面栈与并发。支付宝采用 AlipayDocs 官方国内文档源，避免混用不同钱包宿主的接口细则。
>
> 资料只说明公开契约，不推断厂商内部类名、线程、下载任务或原生路由实现。本次不重新调查 DDM 能力，不修改 SDK；第 6、8 节保留行业事实与本项目映射的设计记录，所对应 SDK 契约已确认并迁移。
>
> 2026-09-16：本期排除 reLaunch 及隐式清栈。厂商资料中的相关行为保留为事实，但第 8 节此前建议的“显式跨 App 打开时重建入口栈”已撤回。现行 SDK 接入与范围见 [SDK README](../../pkgs/mini_app_sdk/README.md)，设计记录见 [SDK 契约草案](mini-app-sdk-contract-draft.md)；当前工具与独立服务端的实现和命令见 [mini_app_tool README](../../pkgs/mini_app_tool/README.md)。

## 结论先行

主流方案通常把“应用内页面导航”和“打开另一小程序”分成两组 API；业务传目标与参数，平台运行时管理代码准备、页面栈与生命周期。导航调用成功、目标首次渲染、页面关闭及业务结果是不同事件，不能合并成一个未经定义的 `Future`。[微信：navigateTo](https://developers.weixin.qq.com/miniprogram/dev/api/route/wx.navigateTo.html)、[微信：navigateToMiniProgram](https://developers.weixin.qq.com/miniprogram/dev/api/navigate/wx.navigateToMiniProgram.html)、[抖音：运行流程](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/beginner/running-process)

并发并非完全没有规范：微信明确规定路由事件排队依次处理；但这不等于各平台都保证相同规则，也不等于下载任务必须串行。[微信：路由时机](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/route.html)

## 1. 目标参数：应用内 path，与跨 App 身份分开

| 场景 | 微信 | 支付宝 | 抖音 |
| --- | --- | --- | --- |
| 当前小程序内打开页 | `wx.navigateTo({url})` | `my.navigateTo({url})` | `tt.navigateTo({url, query})` |
| 打开另一小程序 | `wx.navigateToMiniProgram({appId, path, extraData})`，另支持短链入口 | `my.navigateToMiniProgram({appId, path, query, extraData})` | `tt.navigateToMiniProgram({appId, path, extraData})` |
| 返回来源小程序 | `wx.navigateBackMiniProgram({extraData})` | `my.navigateBackMiniProgram({extraData})` | `tt.navigateBackMiniProgram({extraData})` |

表中应用内 `url` 是页面路径，可携带 query，不是要求业务构造统一的 `miniapp://appId/path`。抖音的独立 `query` 参数会合并进 URL，重复键按文档规则处理；这是抖音的扩展，不能直接泛化为所有平台的应用内接口。[微信：navigateTo](https://developers.weixin.qq.com/miniprogram/dev/api/route/wx.navigateTo.html)、[支付宝：navigateTo](https://raw.githubusercontent.com/AlipayDocs/open-docs/main/mini/api/%E5%9F%BA%E7%A1%80API/%E7%95%8C%E9%9D%A2/%E8%B7%AF%E7%94%B1/my.navigateTo.md)、[抖音：navigateTo](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/api/navigation/tt-navigate-to)

跨 App 的 `appId` 标识目标应用，`path` 选择该应用页面，`extraData` 是应用间传递的数据。支付宝还区分 `path` 上的页面 query 与独立的应用启动 `query`；后者由 App 启动/显示入口取得。不同入口的字段不应在框架内部随意混成同一份数据。[微信：navigateToMiniProgram](https://developers.weixin.qq.com/miniprogram/dev/api/navigate/wx.navigateToMiniProgram.html)、[支付宝：navigateToMiniProgram](https://github.com/AlipayDocs/open-docs/blob/main/mini/api/%E5%BC%80%E6%94%BE%E8%83%BD%E5%8A%9BAPI/%E5%B0%8F%E7%A8%8B%E5%BA%8F%E7%9B%B8%E4%BA%92%E8%B7%B3%E8%BD%AC/my.navigateToMiniProgram.md)、[抖音：navigateToMiniProgram](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/api/open-interface/mini-app-forward/tt-navigate-to-mini-program/)

以下是自拟的微信调用示例，仅对比语义：

```javascript
// 同 App 的详情页。
wx.navigateTo({ url: '/pages/detail/index?id=42' });

// 另一个 App 的详情页。
wx.navigateToMiniProgram({
  appId: '目标小程序的实际 appId',
  path: 'pages/detail/index?id=42',
  extraData: { source: 'cart' },
});
```

因此，统一 URI 可以是我们接收外部链接的格式，但“所有内部导航方法必须只接收 URI”不是业界共同要求。

## 2. 方法、返回值、失败与取消

### 2.1 方法表示页面栈操作

| 业界方法 | 主要语义 | 与 Flutter 命名的概念类比 |
| --- | --- | --- |
| `navigateTo` | 保留当前页，打开新页 | push |
| `navigateBack({delta})` | 返回一层或多层 | pop / popUntil 类操作 |
| `redirectTo` | 关闭当前页，打开新页 | replace |
| `reLaunch` | 关闭全部页，打开目标页 | reset 页面栈 |
| `switchTab` | 切换已声明 Tab，清理相应非 Tab 页 | 独立的 Tab 操作 |

这是普通页面栈语义的概括，不是承诺 Flutter API 与小程序 API 一一等价；Tab 存活实例、根页返回等细节仍按各平台定义处理。[微信：页面路由](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/route.html)、[抖音：页面路由](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/miniapp-framework/logic-layer/page-path)

### 2.2 打开调用结束，不是等用户关闭页面

- `success`：导航接口调用成功。
- `fail`：导航接口调用失败。
- `complete`：无论调用成功或失败都会触发；不是页面业务完成。

微信、支付宝、抖音都公开这组回调。微信部分 API 支持 Promise，未传 `success` / `fail` / `complete` 时可使用 Promise 风格；这只是同一次接口结果的表达方式，不会自动变为“等待目标页 pop 后得到结果”。[微信：API 使用](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/api.html)、[支付宝：navigateTo](https://raw.githubusercontent.com/AlipayDocs/open-docs/main/mini/api/%E5%9F%BA%E7%A1%80API/%E7%95%8C%E9%9D%A2/%E8%B7%AF%E7%94%B1/my.navigateTo.md)、[抖音：navigateTo](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/api/navigation/tt-navigate-to)

微信进一步明确：`success` 表示该路由已确定执行，但实际页面创建、跳转或销毁可能尚未发生。它不证明目标页首帧完成，更不证明业务内容可用。[微信：路由时机](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/route.html)

支付宝跨 App 文档给出更直观的边界：目标未上架时，调用可能仍触发 `success`，随后用户看到平台提示页。故不能拿平台打开回调代替我们自己的 App 初始化或首屏健康检查。[支付宝：navigateToMiniProgram](https://github.com/AlipayDocs/open-docs/blob/main/mini/api/%E5%BC%80%E6%94%BE%E8%83%BD%E5%8A%9BAPI/%E5%B0%8F%E7%A8%8B%E5%BA%8F%E7%9B%B8%E4%BA%92%E8%B7%B3%E8%BD%AC/my.navigateToMiniProgram.md)

### 2.3 业务数据回传是另一条通道

微信和支付宝的 `navigateTo` 提供 `events` 与 `success.eventChannel`，目标页取得 opener 通道后发消息。通道可用于页面间双向通信，不限于页面关闭；`navigateBack` 本身没有 Flutter 风格的泛型 `result` 参数。[微信：navigateTo](https://developers.weixin.qq.com/miniprogram/dev/api/route/wx.navigateTo.html)、[微信：navigateBack](https://developers.weixin.qq.com/miniprogram/dev/api/route/wx.navigateBack.html)、[支付宝：navigateBack](https://raw.githubusercontent.com/AlipayDocs/open-docs/main/mini/api/%E5%9F%BA%E7%A1%80API/%E7%95%8C%E9%9D%A2/%E8%B7%AF%E7%94%B1/my.navigateBack.md)

跨 App 返回则由 `navigateBackMiniProgram({extraData})` 传数据，来源 App 在 `onShow` 收取，不是延迟完成最初打开 API 的 `success`。[微信：navigateBackMiniProgram](https://developers.weixin.qq.com/miniprogram/dev/api/navigate/wx.navigateBackMiniProgram.html)、[支付宝：navigateBackMiniProgram](https://raw.githubusercontent.com/AlipayDocs/open-docs/main/mini/api/%E5%BC%80%E6%94%BE%E8%83%BD%E5%8A%9BAPI/%E5%B0%8F%E7%A8%8B%E5%BA%8F%E7%9B%B8%E4%BA%92%E8%B7%B3%E8%BD%AC/my.navigateBackMiniProgram.md)、[抖音：navigateBackMiniProgram](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/api/open-interface/mini-app-forward/tt-navigate-back-mini-program)

本次核验的抖音普通 `navigateTo` 文档只声明 `errMsg` 成功结果，没有在该文档中声明微信式 `EventChannel`。不由“文档未列”推定整个抖音平台绝无页面通信能力。[抖音：navigateTo](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/api/navigation/tt-navigate-to)

### 2.4 失败与取消不能混为一种错误

普通导航可因路径不存在、目标类型不匹配、页面栈限制等失败。跨 App 还有权限与用户确认：抖音要求用户点击事件触发，确认弹窗取消通过 `fail` 返回明确的 cancel 错误；微信也有跨 App 确认取消的失败结果。[抖音：navigateTo](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/api/navigation/tt-navigate-to)、[抖音：navigateToMiniProgram](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/api/open-interface/mini-app-forward/tt-navigate-to-mini-program/)、[微信：navigateToMiniProgram](https://developers.weixin.qq.com/miniprogram/dev/api/navigate/wx.navigateToMiniProgram.html)

上述用户取消不是通用的下载 `abort()` 契约。不能据此声称业务可以随时取消一个已接受的导航；微信明确说明进入 `success` 所代表的确定执行阶段后已不可取消。[微信：路由时机](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/route.html)

## 3. 宿主接入与 splash：运行时负责，业务不建加载导航器

普通业务使用平台已提供的 `wx` / `my` / `tt` API 或 `navigator` 组件，不需要先创建导航控制器、下载业务包再手动 push。抖音明确由宿主展示启动 UI，同时处理包缓存/下载、加载与初始化；框架还向逻辑环境提供 `App`、`Page` 和 `tt` 能力。[抖音：运行流程](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/beginner/running-process)、[支付宝：navigateTo](https://raw.githubusercontent.com/AlipayDocs/open-docs/main/mini/api/%E5%9F%BA%E7%A1%80API/%E7%95%8C%E9%9D%A2/%E8%B7%AF%E7%94%B1/my.navigateTo.md)

这回答的是“小程序业务如何接入平台”。我们自己作为 Flutter 宿主实现框架时，仍需安装 Runtime 与导航适配；厂商的业务 API 文档不会替我们决定 `navigatorKey`、Router 接线或 `splashWidgetBuilder` 的 Dart 参数。

微信也不只有全局函数：`this.router` / `this.pageRouter` 是框架提供的路由对象。页面中两者相同；自定义组件中，前者的相对路径基于组件，后者基于承载页面。这样可避免全局相对路径随着当前页面变化而产生歧义。[微信：Router](https://developers.weixin.qq.com/miniprogram/dev/reference/api/Router)

因此，“统一入口”不等于“一个会被不断改写 currentApp 的全局单例”。对我们的 `MiniAppNavigator.of(context)`，有参考价值的是由框架提供入口并绑定来源，而不是照搬 JS 全局变量的外形。

## 4. 栈与导航归属：同 App、跨 App、插件是三种边界

应用内导航维护页面栈；根页返回不能无条件当作退出 App。微信存活页面栈在普通稳定状态下至少一页；支付宝明确最后一页调用 `navigateBack` 失败，应使用退出小程序接口处理退出。[微信：页面路由](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/route.html)、[支付宝：navigateBack](https://raw.githubusercontent.com/AlipayDocs/open-docs/main/mini/api/%E5%9F%BA%E7%A1%80API/%E7%95%8C%E9%9D%A2/%E8%B7%AF%E7%94%B1/my.navigateBack.md)

跨 App 不只是“把 B 的 Widget 压入 A 的页面栈”。支付宝明确 A → B → 已存在的 A 时，B 退出、A 回到前台；这次指定 `path` 还会关闭 A 原页面并打开目标页。它说明应用容器的返回/复用规则独立于普通页面 push，不代表其他平台全部采取这一规则。[支付宝：navigateToMiniProgram](https://github.com/AlipayDocs/open-docs/blob/main/mini/api/%E5%BC%80%E6%94%BE%E8%83%BD%E5%8A%9BAPI/%E5%B0%8F%E7%A8%8B%E5%BA%8F%E7%9B%B8%E4%BA%92%E8%B7%B3%E8%BD%AC/my.navigateToMiniProgram.md)

插件页面使用显式命名空间：微信为 `plugin://插件别名/公开页面`，抖音为 `插件别名://页面` 或 `pluginID://页面`。插件组件嵌入某页面，与导航进入插件整页不是同一操作。[微信：使用插件](https://developers.weixin.qq.com/miniprogram/dev/framework/plugin/using.html)、[抖音：使用行业插件](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/industry-plugin/industry-plugin-use)

插件还存在权限边界：支付宝规定插件内 `my.navigateTo` 只能打开该插件页面，不能导航到使用者或其他插件页面。微信组件的 `router` / `pageRouter` 是相对路径基准的区别，不能把它扩张为任意跨独立 App 的权限。[支付宝：navigateTo](https://raw.githubusercontent.com/AlipayDocs/open-docs/main/mini/api/%E5%9F%BA%E7%A1%80API/%E7%95%8C%E9%9D%A2/%E8%B7%AF%E7%94%B1/my.navigateTo.md)、[微信：Router](https://developers.weixin.qq.com/miniprogram/dev/reference/api/Router)

因此，对我们“A 的共享组件挂在 B 页面中”的情况，需要区分路由命名空间、展示栈和操作权限；不能仅从 Widget 的视觉位置推断全部归属。本项目已确定默认导航绑定属于提供方 A；返回权限的行业参照见第 8.2 节，当前页面/根页返回的具体方案见 SDK 草案 B1、B2。这是本项目的适配，不是对厂商内部实现的推断。

## 5. 连续异步打开：微信有排队契约，下载调度仍是另一层

微信明确：当前路由未处理完成时，后续路由事件等待并排队依次执行。它约束路由事件的处理顺序；不能仅凭某个 bundle 较早下载完成，就推定它一定更早入栈。公开说明没有逐一展开进入路由队列前的包准备调度，也没有承诺所有小程序共享一个全局队列。[微信：路由时机](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/route.html)

需要避免三种过度推断：

1. “路由依次执行”不证明包下载、预加载或初始化任务全部串行。
2. 微信的保证不自动成为支付宝与抖音相同的公开契约；本次核验的两家导航 API/路由说明未给出同等细致的连续调用调度保证。
3. “排队”不等于重复点击必然去重，也不等于后一次导航会取消前一次；没有依据时不能替厂商补上 last-wins 或 single-flight 规则。

第 2 项是本次文档覆盖范围内的未知，不是宣称平台没有内部队列。[抖音：页面路由](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/miniapp-framework/logic-layer/page-path)、[支付宝：navigateTo](https://raw.githubusercontent.com/AlipayDocs/open-docs/main/mini/api/%E5%9F%BA%E7%A1%80API/%E7%95%8C%E9%9D%A2/%E8%B7%AF%E7%94%B1/my.navigateTo.md)

## 6. 对 Flutter DDM 设计的映射：已确认的 SDK 契约

已有讨论明确的方向：

- 业务通过 `MiniAppNavigator` 发起导航，不自行判断包缓存或组织下载/启动流程。
- 宿主定制项命名为 `splashWidgetBuilder`；框架决定展示时机。
- `MiniAppNavigator.of(BuildContext)` 由框架绑定导航来源；包内 `MiniApp` 四方法协议不因此增加导航 getter。
- 2026-09-10 确定目标参数：保留单一 `push`，位置参数为 `String route`，可选具名参数为 `String? appId` 和 `Object? args`。appId 为 null 时在 Navigator 绑定的小程序内跳转；非 null 时进入显式目标 App 的打开流程。没有 App 绑定的宿主入口需要显式传入 appId。详见[框架设计第 7.6 节](flutter-ddm-mini-app-framework-design.md#76-框架统一提供-navigatorof-风格的导航入口)。
- 2026-09-14 确定返回值：`push<T extends Object?>` 返回 `Future<T?>`，等待目标页的 `pop<T>(result)`；不以下载完成或页面展示作为完成时点。最终准备失败走同一 Future 的错误分支，用户在 splash 阶段返回得到 null；原地重试时保持原 Future 等待，不额外暴露打开任务对象。完整签名及约定见[框架设计第 7.7 节](flutter-ddm-mini-app-framework-design.md#77-push-与-pop-的结果约定)。
- 2026-09-14 确定共享组件的默认导航绑定：A 的组件嵌入 B 时，组件内部的 `MiniAppNavigator.of(context)` 绑定提供方 A 的会话与锁定版本；省略 appId 打开 A 的页面，显式传入 B 的 appId 打开 B 的页面。组件外部的 B 页面仍绑定 B，底层页面栈继续由宿主管理，不为组件新建 Flutter Navigator。跨 App 实例复用、具体展示栈和 pop 权限不由默认绑定一并决定。详见[框架设计第 7.6 节](flutter-ddm-mini-app-framework-design.md#76-框架统一提供-navigatorof-风格的导航入口)。
- 2026-09-15 收敛方向：运行复用、返回、保活和排队优先采用已有行业惯例，不再把每个实现选择都交给业务方讨论。第 8 节以微信为主要参照、支付宝与抖音交叉验证，分别列出公开依据和本框架的默认映射；后者不冒充三家一致的规范。
- 2026-09-16 明确本期不考虑 reLaunch 语义或 API，也不通过跨 App push 隐式清栈。其后 [SDK 契约分组](mini-app-sdk-contract-draft.md#9-设计确认清单与下一阶段门槛)已确认并迁移，不再是当前待讨论项。

下表集中列出已确认的目标参数、返回值与共享组件默认导航绑定，具体接入见 SDK README：

| 问题 | 可以借鉴的边界 | 本项目已确认映射 |
| --- | --- | --- |
| 目标表示 | 分清当前 App 路由与目标 App 身份 | 单一 push 与可空 appId 已确认；显式相同 appId 的运行选择见 SDK 草案 B1，路径与外部 URI 转换见 [SDK 草案第 7 节](mini-app-sdk-contract-draft.md#7-错误与外部-uri-适配草案) |
| Future 含义 | 打开结果与页面关闭结果分离 | 已确定 Flutter 式 `Future<T?>` 页面结果；最终准备失败走同一 Future error，splash 取消返回 null，不额外暴露打开任务 |
| splash 接入 | 由宿主/框架管理启动等待 | 已确定原地重试维持等待、splash 过渡不提前完成结果；完整参数及状态有效期见 SDK 草案第 5 节，已确认并迁移 |
| 连续请求 | 栈修改顺序不能偶然取决于网络速度 | 已确定队列不等待页面结果 Future；按第 8.4 节收敛为有序导航、共享准备但不合并页面结果的默认映射建议 |
| 共享组件 | 来源命名空间、承载页、权限可以不同 | 默认提供方绑定已确认；按第 8.1、8.2 节的行业参照收敛，消费入口和生命周期见 SDK 草案；第 8.2 节的清栈建议不再适用 |

本项目[框架设计](flutter-ddm-mini-app-framework-design.md#91-统一打开入口与冷启动)要求“用户关闭 splash 或撤销请求后，下载完成也不能晚到 push”，用户从 splash 返回时以 null 完成本次结果。这是已确认并迁移的自研导航约束，不是假定厂商公开了相同取消实现。共享准备与每次导航的结果、取消分别管理，具体约定见 SDK 草案第 4.4 节。

## 7. 阅读边界

导航端点权限、宿主支持、基础库版本与页面栈额度会演进；本文优先记录语义，不把当前数字限制当成架构要求。不同平台的运行时边界不等于 Dart/Flutter 的对象或 Widget 边界。

启动等待 UI 与业务 Page 的创建时机继续参见本仓库 [mini-app-page-opening-flow.md](mini-app-page-opening-flow.md)；路由静态声明参见 [mainstream-mini-app-routing.md](mainstream-mini-app-routing.md)。本报告只补充导航的公开接口与可观察行为。

## 8. 2026-09-15：优先采用行业惯例的默认映射

本节回应“这些问题是否可以直接对齐业界”。答案是可以采用成熟基线，不必让业务方逐项选择策略。但需区分共同方向、明确选用的厂商行为，以及 Flutter DDM 共享组件模型的适配；不能用“业界一致”掩盖真实差异。以下方向不修改已确认的 MiniApp 四方法、单一 push、提供方默认绑定和页面结果 Future。2026-09-16 之后，具体参数与本期页面映射统一以 SDK 契约草案为准，本节不保留与“排除 reLaunch”相反的迁移要求。

### 8.1 App 复用：普通运行热恢复，组件运行参考插件作用域

微信、支付宝和抖音都区分冷启动与尚未销毁时的热启动；热恢复不要求重新执行一次应用初始化。插件则随使用者运行，并不是一个已独立打开的提供方小程序的远程 App 对象。官方证据及差异见[运行复用与生命周期核验](mini-app-runtime-reuse-lifecycle-alignment.md)。

默认映射建议：

- 同一宿主运行域、用户身份和发布环境下，独立打开某 appId 时，优先恢复该应用尚未结束且允许恢复的运行；不存在时才创建新 App。复用沿用其锁定版本，不因一次打开而把已有 App 换成后台下载的新版本。
- 共享组件参照插件的使用方作用域：同一使用方 session 内，同一提供方不可变版本复用提供方 App；不同使用方，以及独立打开的提供方 App，默认不共享业务 App 对象。代码产物与创建函数仍可共享。
- 第二条是对插件语义的本项目映射，不是厂商公开了相同的对象或缓存 key。它不改变组件省略 appId 时使用自身提供方会话的已确认规则；显式独立打开 A 不自动借用 B 内部的 A 组件运行。
- 这里约束 App/scope 的业务状态归属，不提供 VM 级隔离；同一 Dart library 的 static 状态仍受[框架设计第 4.3 节](flutter-ddm-mini-app-framework-design.md#43-运行时拓扑一个-engine一个-ui-isolate)所述限制。

### 8.2 页面与应用返回分层，不把组件身份当作任意 pop 权限

支付宝明确：A → B → 已打开的 A 时，将 A 切回前台，后开的 B 退出；若指定 path，还会关闭 A 的旧页面并打开目标页。微信也区分重建目标页面与满足条件的原页面恢复；`noRelaunchIfPathUnchanged` 默认关闭，不能把热恢复一律说成保留原页面。[支付宝：已打开目标的跳转行为](https://raw.githubusercontent.com/AlipayDocs/open-docs/main/mini/api/%E5%BC%80%E6%94%BE%E8%83%BD%E5%8A%9BAPI/%E5%B0%8F%E7%A8%8B%E5%BA%8F%E7%9B%B8%E4%BA%92%E8%B7%B3%E8%BD%AC/my.navigateToMiniProgram.md)、[微信：跨小程序打开](https://developers.weixin.qq.com/miniprogram/dev/api/navigate/wx.navigateToMiniProgram.html)

当前范围修订：上述重建目标页面栈仅保留为行业事实，不纳入本期。保留“可以恢复存活 App，运行复用与页面处理分开”的方向；不再因为显式给出 appId/route 就自动清空目标旧页面。无 reLaunch 时每次 push 如何创建 Page、A → B → A 的返回位置和相同 appId 的解析，集中见 [SDK 草案 B1](mini-app-sdk-contract-draft.md#42-b1本期页面行为与显式-appid-的默认草案)，已确认并迁移。

返回权限采用微信的明确参照：插件调用 `navigateBack` 需要当前处于该插件页面，不能从使用方页面越权返回。映射到本框架，A 组件嵌入 B 页面时，不能仅因取得 A 的 Navigator 就直接 pop B 页面；A 自己的页面处于可操作的栈顶时才允许执行对应返回。需要关闭 B 页面时，由 B 自身处理组件事件，不为组件新增隐式使用方导航器。[微信：navigateBack 页面权限](https://developers.weixin.qq.com/miniprogram/dev/api/route/wx.navigateBack.html)

应用内页面返回与退出/返回另一小程序也应分层：微信和支付宝的 navigateBack 都保留根页，不能直接当作退出 App。Dart 入口如何委托宿主处理应用边界，属于现有 Flutter interface 的适配，具体建议见 [SDK 草案 B2](mini-app-sdk-contract-draft.md#43-b2根页-pop-的默认草案)，不应宣称厂商原生就有同一个 pop<T>。[微信：页面返回规则](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/route.html)、[支付宝：navigateBack 不退出小程序](https://raw.githubusercontent.com/AlipayDocs/open-docs/main/mini/api/%E5%9F%BA%E7%A1%80API/%E7%95%8C%E9%9D%A2/%E8%B7%AF%E7%94%B1/my.navigateBack.md)

### 8.3 生命周期：隐藏、后台保留、回收是不同事件

采用“默认可热恢复、由宿主决定回收”的方向，而不是把所有界面离开都解释成 close。各平台的后台时间和回收条件并不相同，不把某个平台的分钟数写进公共协议。App 的结束回调也不能成为进程被系统终止时保证执行的持久化机制。官方来源见[生命周期核验](mini-app-runtime-reuse-lifecycle-alignment.md)。

默认映射建议：

- onHide/appHide 表示隐藏或退后台，不立即关闭业务 App；宿主可按空闲时间、内存压力和退出策略回收。零页面、组件和准备操作引用意味着可以进入空闲回收，不是每次必须立即关闭。
- 正常回收由框架清理 App、scope 和其资源引用，close 至多一次；进程强制终止不保证收到业务回调。
- 共享组件没有独立应用前后台，这是本框架需要的适配：提供方运行有任一可见页面或可见组件承载面时为可见，最后一个不可见时隐藏，宿主后台时整体隐藏；不按 build 次数或滚动露出的像素触发应用显隐。使用方作用域仍持有的组件或有效准备操作不能被当作无人使用而回收。组件自身继续使用 Widget 挂载/卸载，不伪造页面生命周期。
- 隐藏、退出应用打开记录、页面被销毁和 App 被回收必须分别记录；不能把 appHide 或保活到期直接当作所有 push Future 的页面返回结果。正常回收时先按真实页面终止完成相应结果，再释放运行引用。

### 8.4 连续请求：采用有序路由，不让下载速度决定栈顺序

微信公开保证路由事件排队依次处理，并区分可拒绝阶段与已经确定执行、不可取消的阶段。它没有承诺“所有厂商、所有跨 App 下载均进入同一个全局队列”，也没有规定相同点击必须合并。[微信：路由时机](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/route.html)

按这一参照给本框架确定默认映射建议：

1. 在同一个宿主导航域内，已接受且仍有效的请求按接收顺序推进路由提交；B 先请求、C 后请求，即使 C 已缓存也不越过等待中的 B。B 完成路由提交，或最终失败、取消后，再推进后续有效请求。独立导航域不强制互相阻塞。
2. 下载/预取可以并行，包下载与代码加载继续 single-flight；有序的是导航提交，不是要求所有网络任务串行。上述将准备请求纳入有序调度的范围是本框架选择，不声称是微信公开的内部下载算法。
3. 两次通过校验并被接受的 push 保留独立导航及结果；不按 route/args 自动合并，也不让第二次隐式取消第一次。业务按钮防抖可以独立存在，但不成为下载去重或页面结果关联的替代实现。
4. 用户取消或来源卸载，只终止对应尚未提交的请求并释放其引用；其他仍有效请求不受影响。路由提交后，用户离开按页面返回处理，不能把它重新解释成下载取消。
5. 队列只等待准备与路由提交阶段结束，不等待页面关闭结果；沿用既定的 splash 取消返回 null、原地重试保持等待、失败走 Future error 和取消后禁止晚到 push。

### 8.5 与已确认 interface 的适配边界

不重新引入 MiniAppDefinition、双导航入口或公开的下载任务。厂商的应用返回、后台保留并没有 Flutter 的页面结果 Future；不能把它们的 success/onShow 直接拿来完成 `push<T>`。reLaunch 和业务清栈已移出本期范围，不再要求同时定义清栈与旧页面结果的关系。

“复用 App 但创建本次目标 Page”“页面返回而 App 继续保留”“组件无权 pop 使用方页面”及正常路由结果/释放的验收要求已随 SDK 迁移，设计记录见 [SDK 草案第 8 节](mini-app-sdk-contract-draft.md#8-验收要求只写要求不写测试)。普通页面被覆盖时保持原结果等待，正常返回或被宿主实际移除时正确收尾；splash 过渡不能提前完成页面结果。本轮核对文档，不新增测试或改变这些行为。
