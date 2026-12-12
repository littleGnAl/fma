# 主流小程序打开页面的流程

> 核查日期：2026-09-06。
>
> 范围：以微信公开运行机制和路由契约为主，抖音、支付宝 / IAP 文档补充对照。
>
> 资料口径：官方文档；微信页面本次经普通 HTTP 请求读取到正文，抖音与支付宝页面通过网页读取核查。没有搜索 DDM 官方代码。本文描述公开行为，不推定宿主内部类、线程调度或所有回调的精确交错顺序。
>
> 文档状态（2026-10-28）：行业资料保留原核查时点；第 10 节及后续 Flutter MVP 对照是早期实现快照与设计讨论，不是现行 SDK 契约，也不重新打开已经确认的选择。现行接入与运行行为见 [SDK README](../../pkgs/mini_app_sdk/README.md)，构建及服务端边界见 [构建工具文档](../../pkgs/mini_app_tool/README.md)，目录和运行入口见 [根 README](../../README.md)。

## 1. 先区分三种“打开”

“打开页面”可能是创建一个小程序运行实例、恢复已有实例，也可能只是在正在运行的小程序中改变页面栈。`session` 是本项目用于描述一次运行实例的术语，不是微信公开 API 的统一命名。下表的 App 列按常规主包路径描述；独立分包中主包 App 延迟注册的例外见第 4 节。

| 情况 | 小程序运行实例 | 页面处理 | 是否触发 App 初始化 |
|---|---|---|---|
| 小程序尚未运行，或已被销毁 | 冷启动，重新初始化运行环境和应用代码 | 创建本次启动页 | 触发一次 `onLaunch` |
| 实例仍存活，用户从后台重新进入 | 热启动，即原实例切前台 | 按入口场景恢复页面或重新路由 | 不重新初始化 App |
| 已运行的小程序内部 `navigateTo` / `redirectTo` 等 | 沿用当前运行实例 | 创建、复用或销毁 Page | 不因普通页面导航重新初始化 App |

冷启动 / 热启动的判定依据是运行实例是否还活着。代码包已经缓存在磁盘，并不意味着还有存活的实例；因此完全可以发生“冷启动，但不用重新下载已有包”。[微信：运行机制](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/operating-mechanism.html)、[微信：更新机制](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/update-mechanism.html)、[抖音：运行时](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/runtime)

表中的 App 生命周期依据初始化、前台和后台事件契约；普通导航操作 Page 的依据是官方页面路由说明。这里不把宿主内部的预热进程、预创建容器或复用引擎等同于业务 App 已经启动。[微信：App](https://developers.weixin.qq.com/miniprogram/dev/reference/api/App.html)、[微信：页面路由](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/route.html)

## 2. 微信：从外部进入时，path 与实例存活状态共同决定页面

微信明确区分不带 `path` 的 A 类场景与带 `path` 的 B 类场景：[微信：运行机制——小程序启动时打开的页面](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/operating-mechanism.html)

| 微信入口 | 冷启动：原实例已不存在 | 热启动：原实例仍存活 |
|---|---|---|
| 不带 `path` | 按 `restartStrategy` 选择首页或上次退出页面 | 保留上次浏览状态 |
| 带 `path` | 创建指定路径的启动页 | 通过 `autoReLaunch` 重加载到指定路径 |

因此，“从最近使用返回原页面”和“从分享 / schema 等入口携带新 path 进入”不能合成一个无条件的 resume。微信热启动的 `autoReLaunch` 可以销毁原有页面并创建目标页，同时继续使用原有 AppService；这仍然不是一个新的 App 初始化。[微信：运行机制](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/operating-mechanism.html)、[微信：页面路由——重加载](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/route.html)

微信无 `path` 的冷启动默认进首页；`restartStrategy` 可以改变这个选择，但回到同一路径不等于恢复原 Page 对象或全部 UI 状态。需要恢复的数据应通过退出状态等机制保存和还原。[微信：运行机制——重新启动策略与退出状态](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/operating-mechanism.html)

这张表是微信的公开规则，不推广成所有平台的统一策略。抖音 `App.onShow` 包含 `path`、`query`、`scene` 和 `showFrom`，区分 schema 拉起与一般前后台切换；支付宝 / IAP 的 App 文档也允许在后台实例被 schema 重新唤起时，通过 `onShow` 获取入口参数。仅凭这些参数定义，不能推出它们在所有入口下都采用微信相同的页面栈重置规则。[抖音：App](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/miniapp-framework/logic-layer/start-app)、[支付宝 / IAP：Register Mini Program](https://miniprogram.alipay.com/docs/miniprogram/mpdev/framework_app_register-mini-program)

## 3. 关闭界面、退后台与销毁不是同一事件

微信明确把点击胶囊关闭、离开小程序、宿主切后台和锁屏等列为进入后台的方式。后台可以进一步进入挂起状态，此时保留内存状态但停止 JS 执行；长时间未使用或资源紧张才会销毁实例。具体保留时间是客户端策略，不能作为自研 runtime 必须复制的协议常量。[微信：运行机制——前台与后台、挂起、小程序销毁](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/operating-mechanism.html)

抖音与支付宝 / IAP 同样说明，右上角关闭通常先切后台，并非立即销毁。抖音文档当前写出后台超时和资源回收条件；支付宝 / IAP 文档以“一段时间”及资源压力描述回收。两者支持相同的概念分层，但没有统一的跨平台保活时长保证。[抖音：运行时](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/runtime)、[支付宝 / IAP：Mini Program Operation Mechanism](https://miniprogram.alipay.com/docs/miniprogram/mpdev/framework_mini-program-operation-mechanism)

还要区分“页面栈为空”与“用户关掉整个小程序界面”。微信当前路由文档保证，冷启动完成后，除路由执行中间状态，存活小程序的页面栈至少有一页；只剩一页时，`navigateBack` 请求失败。因此不能把主流的关闭按钮简单建模成 `pop` 最后一页。[微信：页面路由——页面栈、页面返回](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/route.html)

## 4. App 生命周期与 Page 生命周期分别描述什么

在常规主包启动路径中，App 初始化发生一次，启动或切前台会产生 App 显示事件，切后台产生 App 隐藏事件。微信 `getApp` 获取全局唯一的 App 实例；抖音同样说明一个 App 实例由各页面共享。独立分包存在主包 App 尚未注册的特殊路径，不能将“所有入口立即调用主包 App”作为普遍前提。[微信：App](https://developers.weixin.qq.com/miniprogram/dev/reference/api/App.html)、[微信：getApp](https://developers.weixin.qq.com/miniprogram/dev/reference/api/getApp.html)、[抖音：App](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/miniapp-framework/logic-layer/start-app)、[微信：独立分包](https://developers.weixin.qq.com/miniprogram/dev/framework/subpackages/independent.html)

| Page 事件 | 公开语义 | 不能代替什么 |
|---|---|---|
| `onLoad(query)` | 当前 Page 实例加载，接收打开它的参数；实例只触发一次 | 不能表示每次返回到该页 |
| `onShow()` | 页面显示或切前台，可重复触发 | 不保证初次渲染已经完成 |
| `onReady()` | 页面初次渲染完成，实例只触发一次，可与视图层交互 | 不保证异步业务数据、图片、所有组件和业务初始化都已完成 |
| `onHide()` | 页面隐藏或切后台 | 不表示页面已卸载 |
| `onUnload()` | 页面实例卸载 | 不表示整个小程序实例同时销毁 |

事件定义来自微信和抖音官方 Page 文档；`onReady` 不等于业务全部就绪是根据其“初次渲染”定义及异步内容可以继续加载作出的边界解释。抖音占位组件还明确允许真实组件在页面 `onReady` 之后才实例化，这直接排除了将它理解为所有组件都已就绪。[微信：Page](https://developers.weixin.qq.com/miniprogram/dev/reference/api/Page.html)、[抖音：页面生命周期](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/miniapp-framework/logic-layer/page-lifecycle)、[抖音：占位组件——生命周期](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/custom-component/placeholder)

新 Page 的简化阶段可写成 `onLoad → onShow → 初次渲染完成 / onReady`。这表达公开生命周期边界，并不承诺它们与路由 API 回调、路由动画、分包下载事件、组件事件及网络响应之间存在一个跨平台统一的完整串行时间线。[微信：Page](https://developers.weixin.qq.com/miniprogram/dev/reference/api/Page.html)、[抖音：页面生命周期](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/miniapp-framework/logic-layer/page-lifecycle)

## 5. reLaunch 与 applyUpdate 必须分开

| 操作 | 页面与 AppService | 版本语义 |
|---|---|---|
| `navigateTo` 等普通应用内导航 | 处理当前实例的 Page 集合 | 不是更新版本的操作 |
| `reLaunch` | 清理现有页面、创建目标页，继续使用当前 AppService | 不是应用更新或新 App 冷启动 |
| 微信 `autoReLaunch` | 带 path 的热进入触发同类页面重加载 | 同上，原 JS 全局状态继续存在 |
| `UpdateManager.applyUpdate()` | 新版本下载完成后，重启小程序并使用新版本 | 明确的更新应用边界 |

微信路由文档明确说明，`reLaunch` / `autoReLaunch` 不重启 AppService JavaScript 运行环境，不重新注入已运行的小程序代码，不重置 JS 全局变量或全局状态。这里说的是不会重新初始化整个运行实例；目标页缺少的依赖包是否需要准备，由页面与分包加载流程决定。[微信：页面路由——重加载](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/route.html)

微信 `applyUpdate` 则要求在新版本下载完成、收到 `onUpdateReady` 后调用，并明确以新版本重启。抖音的 `reLaunch` 定义同样是关闭所有页面后打开目标页，其 `applyUpdate` 则明确强制应用新版本并重启。[微信：UpdateManager.applyUpdate](https://developers.weixin.qq.com/miniprogram/dev/api/base/update/UpdateManager.applyUpdate.html)、[抖音：tt.reLaunch](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/api/navigation/tt-re-launch)、[抖音：UpdateManager.applyUpdate](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/api/foundation/update/update-manager/update-manager-apply-update)

微信在冷启动时既有同步更新路径，也有使用旧缓存启动、后台准备新版本、下次冷启动应用的异步路径。普通内部导航与这种应用启动选版机制应分开解释。根据这些公开契约，本项目如果把版本绑定到一次运行实例，那么 `reLaunch` 应只重建 Page，`applyUpdate` 才结束原实例并启动新版本；这是对项目的语义映射建议，不是声称平台内部使用本项目的 `sessionRelease` 字段。[微信：更新机制](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/update-mechanism.html)

## 6. 公开资料能回答与仍需定义的边界

- 官方已经回答：冷热启动、微信有无 path 的恢复规则、页面栈操作、App / Page 事件含义，以及 `reLaunch` 和版本更新重启的区别。
- 官方资料不构成统一保证：各宿主实例保活时长、每种外部入口的全平台重用策略、系统强杀前是否能完成业务清理、完整回调交错顺序。
- 本项目需要自行定义：哪些宿主打开动作是恢复实例，哪些是向实例投递新入口；关闭界面是保活还是销毁；实例销毁与页面替换期间的资源归属。这些应作为单独的框架决策讨论，不从“最后页面关闭就释放”反向推定业界都如此实现。

本节边界来自以上公开契约与自研接口需要做出的选择；它不新增项目设计决策。支付宝 / IAP 所引英文运行机制和 App 文档标注于 2021 年，应作为该产品线公开模型的补充证据，不作为 2026 年支付宝中国版所有入口行为的完整承诺。

## 7. 打开请求提供目标，平台负责准备实现

外部打开请求可以归纳为 `appId + path + query + 入口场景`。这是一种解释用的统一表示，不是声称所有入口都使用同一张请求表。例如抖音公开的 `tt.navigateToMiniProgram` 接收 `appId` 和可带 query 的 `path`，内部导航 `tt.navigateTo` 则只需要应用内路径，因为应用上下文已经确定。[抖音：跨小程序跳转](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/api/open-interface/mini-app-forward/tt-navigate-to-mini-program)、[抖音：navigateTo](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/api/navigation/tt-navigate-to)

对于微信式页面声明，`pages` / `subPackages[].pages` 给出页面路径和分包归属；页面脚本的 `Page(...)` 提供该页面的实现。调用导航时，框架根据已有定义找到目标；缺少代码时先准备代码，随后创建 Page 实例。页面定义的加载与页面实例的创建是不同工作，同一路径多次导航也不意味着每次都重新下载脚本。[既有路由声明调研](mainstream-mini-app-routing.md)、[抖音：普通分包](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/basic-ability/subpackages/basic)、[抖音：navigateTo](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/api/navigation/tt-navigate-to)

配置影响打包与寻址是公开事实，但启动前包定位信息具体以哪些字段放在 meta、包内配置或其他内部产物中，官方没有在这些文档中给出完整线上协议。因此不能将“根据目标 path 准备包”写成“下载完整 app.json 后才能知道分包”，也不能断言服务端每次导航都返回新路由表。

## 8. 冷启动到指定页面的主流程

以下图示描述逻辑依赖。环境准备可提前预热，下载、环境准备和部分代码加载可以并行；它不是严格串行的线程时序图。[微信：启动流程](https://developers.weixin.qq.com/miniprogram/dev/framework/performance/tips/start_process.html)

```mermaid
flowchart TD
  A[接收 appId、目标 path 和参数] --> B[判断需要冷启动]
  B --> C[取得或复用元数据，选择本次运行版本]
  C --> D[确定入口所需包，命中缓存或下载校验]
  B --> E[准备或复用预热的运行环境]
  D --> F[加载所需逻辑、页面定义与渲染代码]
  E --> F
  F --> G[创建目标页面作为初始页面，传入参数]
  G --> H[页面生命周期与初次渲染]
```

微信明确区分元数据准备、代码包准备、逻辑层注入、视图层注入和初次渲染。元数据与代码包均可缓存；首次无缓存需要等待网络，已有缓存时可能先用本地版本启动并异步更新，也可能按平台策略同步更新。冷启动并不意味着必须重新下载，更不意味着每次都直接运行服务端刚发布的版本。[微信：启动流程](https://developers.weixin.qq.com/miniprogram/dev/framework/performance/tips/start_process.html)、[微信：更新机制](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/update-mechanism.html)

以直接进入商品详情页为例，入口所需包取决于页面归属；下表忽略额外插件依赖：

| 目标页归属 | 需要准备的包 | 是否需要先显示首页 |
|---|---|---|
| 主包 | 主包 | 不需要，直接创建目标页 |
| 普通分包 | 主包与目标普通分包 | 不需要，加载主包不等于创建首页 |
| 独立分包 | 目标独立分包，可不下载主包 | 不需要；主包 App 可能尚未注册 |

普通分包对主包的依赖、独立分包可直接启动来自微信与抖音官方文档；“不用先显示首页”是结合指定 path 启动与首个路由创建指定页面得出的结论。[微信：独立分包](https://developers.weixin.qq.com/miniprogram/dev/framework/subpackages/independent.html)、[抖音：独立分包](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/basic-ability/subpackages/independent)、[微信：运行机制](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/operating-mechanism.html)、[微信：页面路由](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/route.html)

普通主包启动会触发 `App.onLaunch` / `App.onShow`；目标 Page 创建后接收 `onLoad(query)`，再经历 `onShow`、初次渲染与 `onReady`。逻辑层负责页面逻辑和初始数据，视图层结合页面结构与样式渲染。异步业务数据仍可在其后返回、更新页面。这里描述的是公开 WebView 渲染路径，不能当作每种原生渲染器的相同实现。[微信：启动流程](https://developers.weixin.qq.com/miniprogram/dev/framework/performance/tips/start_process.html)、[抖音：启动流程](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/experience-optimization/launch/process)

## 9. 已运行小程序内部打开页面

例如页面 A 发起 `navigateTo('/packageGoods/pages/detail?id=123')`，职责可以概括为：

1. 路由请求进入当前小程序的导航队列，校验路径与操作约束；
2. 在本次运行版本中定位目标页面和所属包；
3. 若目标包未缓存，触发下载与校验；若已有可用包则复用，按需加载尚未可用的代码；
4. 框架创建目标 Page、更新页面栈，执行对应生命周期与渲染。

微信规定连续路由依次排队，抖音明确将“跳转至其他包且该包不存在”列为下载场景。把包选择限定在本次运行版本，是结合运行中代码一致性与更新生效规则得到的框架模型；此处不假定厂商使用本项目的 release 数据结构。[微信：页面路由](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/route.html)、[抖音：启动流程](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/experience-optimization/launch/process)、[微信：更新机制](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/update-mechanism.html)

常规非 Tab、非画中画路径中，A 打开 B 的页面生命周期结果是 `A.onHide → B.onLoad(query) → B.onShow`，B 初次渲染后产生 `B.onReady`；返回时 B 卸载，已保留的 A 再次显示，不重做 A 的 `onLoad`。目标包的准备与转场、回调之间的全部交错时序不在这个简化序列中。[微信：页面路由](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/route.html)、[抖音：页面路由](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/miniapp-framework/logic-layer/page-path)、[抖音：页面生命周期](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/miniapp-framework/logic-layer/page-lifecycle)

导航接口成功、转场完成、页面初次渲染和业务内容就绪是不同事件。微信当前路由文档明确，`success` 表示路由确定执行，实际创建、跳转、销毁可能尚未发生；因此不能用它作为首帧成功或新版本健康的证明。[微信：页面路由——路由时机](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/route.html)

## 10. 早期 Flutter DDM MVP 对照（历史讨论）

以下保留当时结合仓库实现提出的讨论点。`ddm_demo/` 是历史目录，源码路径和类型名以代码文本保留，不作为现行实现入口或本轮待确认清单：

- **宿主打开与内部导航**：当时的 `MiniAppManager.open`（历史路径：`ddm_demo/packages/mini_app_runtime/lib/src/mini_app_manager.dart`）每次选择 release 并创建 session，而 `_FlutterMiniAppNavigator.push`（历史路径：`ddm_demo/app/lib/mini_app_mvp_app.dart`）已复用绑定 session 构建目标页面。当时需要补清楚的是外部打开时如何查找已有实例，以及恢复页面、向实例投递新 path、创建新实例之间的规则。
- **App 创建函数与 UI 工厂**：按 2026-09-08 的简化目标协议，先由 `appId` 找到 `.fma`，加载主模块获得 `MiniAppFactory` 函数；宿主创建 `MiniApp`，再调用带 args 的 `pageFactory` 或 `componentFactory`。不再保留公共 Definition / Config。创建函数可复用，App 绑定一次运行；共享组件不新增页面，组件-only 运行也可创建提供方 App。当前建议仍显式指定页面 path，不要求先构建首页。分包定位另定，一个分包不意味着另一个 App；组件的提供方 App 是否跨使用方共享仍待确认。
- **隐藏与销毁**：应分别定义 `hide`、真正结束实例，以及 `reLaunch` 替换页面的过程。页面栈替换期间暂时为空，不能误触发销毁；增加共享组件后，页面全部关闭也不足以判断资源不再使用，还要纳入共享组件和正在准备 UI 的操作引用。若要后台保活，资源引用也随存活实例保留。
- **版本与页面生命周期**：`sessionRelease` 应绑定应用实例，普通导航和 `reLaunch` 不换版；`applyUpdate` 明确结束原实例并创建新实例。此处“重启小程序实例”也应与“重启 Flutter 宿主进程”分开描述。
- **打开完成的定义**：运行时应分别观察请求接受、包就绪、代码就绪、页面创建和首帧；首帧只证明最低展示门槛，不能证明全部业务健康。

## 11. 下载前能否先显示 placeholder：区分宿主启动界面与业务 Page

> 补充核查：2026-09-10。以下结合微信与抖音官方公开流程补充前文，不推定各厂商采用完全相同的内部路由实现。

### 11.1 冷启动：可以先有宿主 UI，业务 Page 则依赖自己的代码

抖音《小程序运行流程》明确描述：宿主先展示带应用图标、名称与加载提示的固定启动界面，并在此期间准备代码包、加载代码、初始化入口页。文档又把读取开发者 `page.js`、创建 Page 实例和页面生命周期列在后续初始化步骤中。[抖音：小程序运行流程](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/beginner/running-process)

微信也把代码包准备、代码注入、页面初始化、首页渲染分为不同阶段，并明确初始首页渲染完成后启动 Loading 才消失。页面自己的网络请求及骨架屏属于后续业务内容准备，不能与启动 Loading 混为一谈。[微信：小程序启动流程](https://developers.weixin.qq.com/miniprogram/dev/framework/performance/tips/start_process.html)

因此，用户所说的两种设计需要分层理解：

- 如果“打开页面”指用户先看见一个宿主界面，那么确实可以先展示启动 / loading UI，再等待代码准备。
- 如果“打开页面”指目标业务 Page 已经创建并运行，那么必须先取得并加载它依赖的代码；不能由尚未下载的业务 Page 自己执行下载自己的代码。
- 上述公开说明没有承诺宿主 loading 对应哪一种原生控制器、是否占用某个内部 route，更没有将它定义为小程序业务页面栈中的一条 placeholder Page。

前两点是对官方启动步骤的分层解释；最后一点是证据边界。宿主 UI 的出现和业务 Page 的创建不是同一个事件，不能只根据肉眼可见的 loading 反推出业务路由栈结构。[抖音：小程序运行流程](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/beginner/running-process)

### 11.2 内部跳转：目标分包未准备好，需要等待，但等待 UI 不是统一契约

抖音优化文档明确：首次进入尚未准备好的分包页面，需要等待分包下载完成，因而可能产生导航延迟；预下载用于降低该等待。[抖音：启动耗时优化——项目内容分包](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/experience-optimization/launch/optimize/launch-time)

微信分包文档同样说明：进入分包页面时，客户端准备相应分包，下载完成后再展示目标页面。这说明目标业务页展示依赖分包准备，但仍未规定等待期间宿主 UI 或内部栈的具体实现。[微信：分包加载](https://developers.weixin.qq.com/miniprogram/dev/framework/subpackages.html)

这项事实支持“框架先准备缺失的目标包，再进入目标业务页面”，但该文档没有规定以下细节：

- 下载期间是否保留来源页、覆盖 loading，或提前展示独立宿主容器；
- 转场动画何时开始，何时提交页面栈；
- loading 是否实现成某个宿主 route，取消与失败如何回到来源页。

因此，不应把首次从外部打开小程序时的固定启动界面直接推广为每一次 `navigateTo` 都先 push 一个 placeholder。内部路由生命周期与成功回调的边界仍按第 9 节理解。

### 11.3 “先准备代码”不等于“每个平台都先下载完整 bundle”

抖音另有流加载机制：下载 `ttpkg` 时即可读取已到达的文件，代码下载和加载可以重叠。官方甚至描述了首屏已显示、用户开始操作、但剩余包内容随后下载失败的情况。因此，“所有业务页面必须等完整 bundle 下载完才能出现”不是跨平台成立的严格规则。[抖音：流加载是什么](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/basic-ability/data-load/what-is-data-loading)

更准确的逻辑依赖是：目标页需要的实现与必要资源先可用，随后才能创建 / 渲染该页；完整包何时下载完成取决于包格式、缓存与平台加载策略。本节不建议本项目复制流加载，也不推定它在所有普通分包和客户端版本上都适用。[抖音：流加载是什么](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/basic-ability/data-load/what-is-data-loading)

### 11.4 不同 loading 概念不要合并

本节讨论的宿主启动面，与第 4 节提到的异步组件占位不同：

- 宿主启动面：业务入口尚在准备，UI 由宿主提供。
- 异步组件占位：承载页面已经具备运行条件，某个尚未就绪的组件先由占位实现替代。
- 业务骨架屏：业务页面已运行，但其业务数据或内容尚未齐备。

这里只区分语义，不将后两种情况当作“先创建未知业务 Page、再在其中下载该 Page 的代码”的证据。异步组件的直接依据见第 4 节；入口页初始化与后续网络数据更新的区别来自官方运行流程。[抖音：小程序运行流程](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/beginner/running-process)

### 11.5 对自研 runtime 的设计启发，非行业内部实现结论

如果采用宿主 loading 容器，可让它承接打开请求、取消、重试与错误展示；下载、校验和代码加载仍由包管理 / 运行时服务负责。包就绪后在同一承载位置显示目标业务 UI，不必把 loading 声明为业务 route，也不应在代码尚未准备好时触发目标业务 Page 的生命周期。

这是基于上述职责分层提出的可选设计，不是对当前 Flutter MVP 的实现修改，也不是要求所有内部跳转都新增宿主 loading route。缓存命中时可直接推进，不需要为了固定动画人为制造等待。

2026-09-10 本项目进一步收敛：上述等待与准备分支全部封装在 `MiniAppNavigator` 内，业务只提交导航请求；宿主启动 UI 的定制入口命名为 `splashWidgetBuilder`。已有可用 App 时内部直接创建并 push 目标页，不强制经过 GatePage；只有安装缓存时仍需内部完成必要的代码加载与 App 创建。详见[框架设计第 9 节](flutter-ddm-mini-app-framework-design.md#9-路由与按需下载)。这是当时的项目设计记录，不是对行业内部实现的断言；现行实现状态以 [SDK README](../../pkgs/mini_app_sdk/README.md) 为准。
