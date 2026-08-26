# 主流小程序运行与动态下发机制：官方资料调研

> 调研日期：2026-08-26  
> 范围：微信小程序、支付宝/IAP 小程序、抖音小程序、百度智能小程序。  
> 证据优先级：厂商开发者文档、厂商官方开源文档仓库、官方开放 API。本文不把第三方拆包文章或逆向结果当作平台事实。

## 1. 结论先行

小程序所谓“动态下发”，通常不是 Web 页面那种每次导航都从业务服务器拉取任意可执行代码，而是以下受平台控制的版本化代码包流程：

1. 开发者用平台 DSL（模板、样式、JavaScript、JSON 配置和静态资源）开发，IDE/平台构建出一个主包以及零到多个分包。
2. 代码包上传到平台，经过版本管理、审核与发布；宿主客户端先取得小程序的版本、权限、配置等元数据，再从平台/CDN 获取对应代码包。
3. 代码包以包为下载、校验、缓存和注入单位。主包包含默认入口、Tab 页面和公共依赖；普通分包在访问其页面时按需下载；独立分包可以在不下载主包的情况下启动（支付宝本次查到的官方国际文档未说明独立分包，不能据此断言支持或不支持）。
4. 同一已下载代码包内的页面跳转主要是框架维护页面栈、创建/隐藏/销毁页面；跳往未缓存的其他分包时，框架/客户端先下载目标包，完成后才展示页面。预下载规则把这一步提前，但不改变包边界。
5. 发布新版本后，平台一般在冷启动检查更新：有的场景同步更新并阻塞启动，有的场景先用本地包启动、后台下载，新包在下次冷启动或用户确认重启后生效。这样避免一次运行中混用新旧代码。

前 5 点中，第 1～4 点分别由四家分包、启动和路由文档直接支持；第 5 点在微信、抖音、百度文档中有直接说明，支付宝官方 UpdateManager 文档确认“由客户端主动下载”，官方 FAQ 对“本次用旧包、下次用新包”的描述标注于 2019 年，本文把它视为历史机制证据而非当前频率承诺。

## 2. 一张统一心智模型

```text
开发源码
  ├─ 全局/页面 JSON（页面清单、Tab、分包、预下载规则）
  ├─ 模板与样式（WXML/WXSS、AXML/ACSS、TTML/TTSS、SWAN/CSS）
  ├─ 逻辑 JS
  └─ 静态资源
       │
       ▼ IDE/平台编译、构建
版本化产物
  ├─ manifest / 元数据（公开文档只描述其用途，未完整公开内部格式）
  ├─ 主包
  ├─ 普通分包 0..N
  ├─ 独立分包 0..N（支持的平台）
  └─ 插件/动态库包（独立版本与下载单元，本文仅列为后续专题）
       │
       ▼ 上传 → 审核 → 灰度/全量发布
平台包服务 / CDN
       │
       ▼ 宿主获取 meta → 选版本 → 下载/校验 → 本地缓存
小程序容器
  ├─ 逻辑层：执行开发者 JS
  ├─ 渲染层：WebView/平台渲染引擎
  ├─ Native bridge：转发线程通信、网络和受控能力
  └─ Router：维护页面栈，跨包时触发/等待包准备
```

这是对各家官方文档共同部分的**归纳模型**，不是任何一家公开的内部类图。微信明确说明获取 meta、从 CDN 下载并校验代码包；抖音也明确说明 meta、本地缓存、CDN、校验和双线程；百度明确说明双线程与按需分包；支付宝明确说明编译构建、包签名和上传。

## 3. 运行时原理

### 3.1 逻辑层与渲染层隔离

- **微信（官方事实）**：小程序基础库内嵌于微信客户端；当前文档列出的 iOS/iPadOS/macOS 逻辑层使用 JavaScriptCore、视图层使用 WKWebView，Android 逻辑层使用 V8、视图层使用 XWeb。基础库版本随客户端分布，开发者不能要求每个用户运行同一个基础库版本，但可设置最低版本。[微信：运行环境](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/env.html)
- **抖音（官方事实）**：TTML/TTSS 在渲染层，JS 在逻辑层；渲染层由 WebView 线程管理，逻辑层由 JSC/V8 执行，二者通信和逻辑层网络请求都经客户端中转，线程通信是异步的。[抖音：小程序启动流程](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/experience-optimization/launch/process)、[抖音：小程序运行时](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/runtime)
- **百度（官方事实）**：官方概览明确称其为双线程模型：逻辑层单独执行 JS 和数据处理，渲染层使用 WebView 处理渲染与交互；当前运行环境文档进一步列出 iOS 新版逻辑层 JSC、Android 新版逻辑层 V8、视图层 WebView/T7。[百度：智能小程序简介](https://smartprogram.baidu.com/docs/develop/api/open/)、[百度：运行环境](https://smartprogram.baidu.com/docs/develop/framework/operating-environment/)
- **支付宝（本次证据边界）**：官方国际站明确介绍 App Container 是安全运行环境、DSL 源码经编译构建成包并签名，但本次未找到同等粒度、可稳定访问的双线程实现说明。因此不能仅凭与其他平台 API 相似就把其当前内部线程/引擎实现写成事实。[Alipay Mini Program 首页：How it works](https://miniprogram.alipay.com/home)

**合理推断**：逻辑/渲染隔离与客户端桥接，是小程序能控制 DOM、网络、设备权限和生命周期的核心。它也解释了 `setData`/数据同步为什么有序列化与跨线程成本。但支付宝的具体线程数、JS 引擎和渲染引擎应单独实测或取得更深入的一手资料。

## 4. 编译与打包产物

### 4.1 微信

**官方明确说明：**

- `app.json` 的 `subPackages` 决定包边界；配置路径内打成对应分包，边界外目录进入主包；Tab 页面必须在主包。普通分包可以引用主包和自身，不能同步引用其他分包（分包异步化除外）。[微信：使用分包](https://developers.weixin.qq.com/miniprogram/dev/framework/subpackages/basic.html)
- 启动时从代码包读取配置和代码并注入 JavaScript 引擎；WXML/WXSS 会被编译成 JavaScript 后注入视图层。[微信：小程序启动流程](https://developers.weixin.qq.com/miniprogram/dev/framework/performance/tips/start_process.html)
- 平台公开了传输/复用层的一些实现：代码包使用 Zstandard 压缩；版本更新可使用增量包；下载优先使用 QUIC/HTTP2；每个代码包计算 MD5，相同包可以复用。[微信：小程序启动流程](https://developers.weixin.qq.com/miniprogram/dev/framework/performance/tips/start_process.html)

**没有被官方公开到足以依赖的内容：**线上包的物理容器格式、完整 manifest schema、增量算法格式、包校验的密码学签名格式或密钥轮换协议。网络上常见的私有包后缀和拆包结构属于逆向观察，不能当作稳定 SDK 契约。

### 4.2 支付宝 / IAP Mini Program

**官方明确说明：**

- DSL 项目由 AXML（结构）、ACSS（样式）、JS（逻辑）等文件组成；文件经过 compilation/construction 形成 package，平台在包上增加 signature 用于安全验证，之后上传平台服务器。[Alipay Mini Program 首页：How it works](https://miniprogram.alipay.com/home)
- `app.json.subPackages` 声明包边界；声明外目录默认进入主包；启动页和 Tab 页面必须在主包；主包和每个分包分别构建，因此相同 JS 模块可能在主包与多个分包中各有一份；普通分包只可引用自身和主包。[支付宝/IAP：Subpackage loading](https://miniprogram.alipay.com/docs/miniprogram/mpdev/basic_capabilities_subpackage_loading)
- IDE 的 Preview、Debug、Upload Version 都会触发应用了分包结构的 package build；代码变更形成新 DSL 版本时，每个版本都要上传代码包。[支付宝/IAP：Subpackage loading](https://miniprogram.alipay.com/docs/miniprogram/mpdev/basic_capabilities_subpackage_loading)、[支付宝/IAP：Create a new version](https://miniprogram.alipay.com/docs/miniprogram/mp_lifecycle/upload)

**证据边界**：官方国际站资料面向可集成 IAPMiniProgram SDK 的 Super App，和中国大陆支付宝客户端的实现/限制可能存在版本差异；中国官方开源 FAQ 可补充历史行为，但具体限制与更新频率必须按目标宿主重新核对。[AlipayDocs/open-docs：小程序接入常见问题](https://github.com/AlipayDocs/open-docs/blob/main/support/%E6%94%AF%E4%BB%98%E5%AE%9D%E5%B0%8F%E7%A8%8B%E5%BA%8F/%E5%B8%B8%E8%A7%81%E9%97%AE%E9%A2%98/%E5%B0%8F%E7%A8%8B%E5%BA%8F%E6%8E%A5%E5%85%A5%E5%B8%B8%E8%A7%81%E9%97%AE%E9%A2%98.md)

### 4.3 抖音

**官方明确说明：**

- 构建分包项目时输出一个或多个包；主包放默认启动页、TabBar 和公共资源/JS，其他内容按配置进入分包。[抖音：分包简介](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/basic-ability/subpackages/introduction)
- 代码加载时，逻辑层从包中读取并注入配置、`app.js` 和页面 JS；TTML/TTSS 被编译成 JavaScript 后注入视图层。[抖音：小程序启动流程](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/experience-optimization/launch/process)
- IDE 上传的是带版本号和更新日志的测试版本代码包，之后进入测试、审核、灰度或全量发布。[抖音：发布上线](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/introduction/develop-process/publish)

### 4.4 百度

**官方明确说明：**

- `App.json.subPackages` 决定包边界；边界外目录进入主包；首页 Tab 必须在主包；普通分包可引用主包和自身，但包间不能直接互引 JS。[百度：普通分包](https://smartprogram.baidu.com/docs/develop/framework/subpackages/)
- 智能小程序需要“发包、有版本”，官方框架采用逻辑层与渲染层分离；开发者工具会编译项目，线上错误恢复可使用编译产出的 sourcemap。[百度：智能小程序简介](https://smartprogram.baidu.com/docs/develop/api/open/)、[百度：自定义编译](https://smartprogram.baidu.com/docs/develop/devtools/smartappdebug_function_compilation/)、[百度：JSError 常见错误处理](https://smartprogram.baidu.com/docs/develop/function/jserror_deal/)

**证据边界**：百度公开文档清晰描述源目录到主/分包的归属，却没有在这些页面公开线上包容器、压缩、代码签名/验签格式。因此只能确认“版本化代码包 + 按配置分包”，不能声称其线上物理包格式与微信或抖音相同。

## 5. 主包、普通分包、独立分包和预下载

| 类型 | 启动/访问行为 | 依赖规则 | 官方证据 |
|---|---|---|---|
| 主包 | 默认入口、Tab 和公共代码；普通启动至少需要它 | 可使用主包内容，通常不能同步反向依赖普通分包 | [微信普通分包](https://developers.weixin.qq.com/miniprogram/dev/framework/subpackages/basic.html)、[支付宝分包](https://miniprogram.alipay.com/docs/miniprogram/mpdev/basic_capabilities_subpackage_loading)、[抖音分包](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/basic-ability/subpackages/introduction)、[百度普通分包](https://smartprogram.baidu.com/docs/develop/framework/subpackages/) |
| 普通分包 | 启动页/路由命中普通分包时，需要主包和目标分包；未缓存则等待下载 | 可引用主包和自身，包间直接同步引用受限 | 同上 |
| 独立分包 | 可不下载主包直接启动；首次进入主包/普通分包时才补下主包 | 不能依赖主包，`App/getApp` 可用性与生命周期有特殊规则 | [微信独立分包](https://developers.weixin.qq.com/miniprogram/dev/framework/subpackages/independent.html)、[抖音独立分包](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/basic-ability/subpackages/independent)、[百度独立分包](https://smartprogram.baidu.com/docs/develop/framework/subpackages_independent/) |
| 预下载 | 进入指定页面后，框架按网络条件提前下载后续分包，减少真正跳转时等待 | 不改变引用规则或包边界 | [微信分包预下载](https://developers.weixin.qq.com/miniprogram/dev/framework/subpackages/preload.html)、[支付宝分包预加载](https://miniprogram.alipay.com/docs/miniprogram/mpdev/basic_capabilities_subpackage_loading)、[抖音分包预下载](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/basic-ability/subpackages/preload)、[百度分包预下载](https://smartprogram.baidu.com/docs/develop/framework/subpackages_preload/) |

重要差异：微信和抖音文档说明分包预下载只通过 `preloadRule` 配置触发；百度既支持全局配置，也提供 `loadSubPackage` 调用。各平台字段默认网络条件、包大小额度和基础库门槛不同，且可能变化，不宜在跨平台抽象中写死。

## 6. 页面路由，以及跳转时到底何时下载

### 6.1 路由本身是页面栈操作

四家都提供基本相同的一组路由语义：

- `navigateTo`：保留当前页面，创建目标非 Tab 页面并入栈；
- `redirectTo`：销毁/替换当前栈顶，再创建目标非 Tab 页面；
- `navigateBack`：弹出一个或多个页面；
- `switchTab`：切到 Tab 页面并清理不再保留的普通页面；
- `reLaunch`：销毁当前页面集合并打开目标页（微信特别说明这是一种路由，不等于重建 AppService JS 环境）。

来源：[微信页面路由](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/route.html)、[支付宝 `my.navigateTo`](https://miniprogram.alipay.com/docs/miniprogram/mpdev/api_ui_route_navigateto)、[支付宝页面栈](https://miniprogram.alipay.com/docs/miniprogram/mpdev/framework_page_getcurrentpages)、[抖音页面路由](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/miniapp-framework/logic-layer/page-path)、[百度路由方式](https://smartprogram.baidu.com/docs/develop/framework/function/)

### 6.2 “点击跳转”与“下载代码”是两个层次

按官方资料可把内部导航分成四种：

| 场景 | 是否需要新下载 | 用户看到的关键路径 |
|---|---|---|
| 目标页与当前页在同一已缓存包 | 否 | Router 校验目标 → 页面栈变化 → 加载目标页 JS/组件 → 生命周期与渲染 |
| 目标页在另一个普通分包，目标包未缓存 | 是 | Router 解析目标包 → 下载并校验目标分包 → 注入/加载目标代码 → 页面栈变化和展示；普通分包还依赖已准备好的主包 |
| 目标页在另一个分包，已被 `preloadRule` 或历史访问缓存 | 通常否 | 直接使用缓存包，跳转延迟接近同包路径，但仍有代码注入/页面创建成本 |
| 从独立分包首次进入主包或普通分包 | 是 | 下载主包；如目标是普通分包，还需目标包，然后注册/触发主包 `App` 相关逻辑并导航 |

其中第一行是根据“页面栈 + 代码包缓存”作出的**合理推断**；后三行有更直接的官方描述：

- 微信明确说明代码包下载除了启动外，也会由页面跳转、预下载、分包异步化触发；启动页所在分包和插件决定要下载多少个包。[微信：小程序启动流程](https://developers.weixin.qq.com/miniprogram/dev/framework/performance/tips/start_process.html)
- 抖音直接列出“页面跳转到其他包且该包不存在”是代码包下载场景；首次进入分包页面仍要等待分包下载，因此会产生跳转延迟。[抖音：小程序启动流程](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/experience-optimization/launch/process)、[抖音：启动耗时优化](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/experience-optimization/launch/optimize/launch-time)
- 百度普通分包文档明确写明：打开分包内页面时，客户端下载对应分包，下载完成后展示。[百度：普通分包](https://smartprogram.baidu.com/docs/develop/framework/subpackages/)
- 支付宝/IAP 文档说明 SDK 初始只加载主包，用户访问相关资源时按需加载分包，并可用预加载改善页面切换。[支付宝/IAP：Subpackage loading](https://miniprogram.alipay.com/docs/miniprogram/mpdev/basic_capabilities_subpackage_loading)

### 6.3 跨小程序跳转是一次新的目标应用启动

跨小程序 API（如 `my.navigateToMiniProgram`）指定目标 appId 和页面路径，权限/联调版本由平台控制。[支付宝官方开源文档：`my.navigateToMiniProgram`](https://github.com/AlipayDocs/open-docs/blob/main/mini/api/%E5%BC%80%E6%94%BE%E8%83%BD%E5%8A%9BAPI/%E5%B0%8F%E7%A8%8B%E5%BA%8F%E7%9B%B8%E4%BA%92%E8%B7%B3%E8%BD%AC/my.navigateToMiniProgram.md) 从运行机制上，宿主需要对目标小程序重新完成 meta、版本选择和目标入口包准备；这是根据各家“启动流程 + 跨小程序 API”作出的**合理推断**。百度还显式提供 `swan.downloadPackage`，可在调用其他小程序前预下载目标小程序的包。[百度：`swan.downloadPackage`](https://smartprogram.baidu.com/docs/develop/api/open/swan-downloadPackage/)

## 7. 版本更新、缓存和生效

### 7.1 微信

- 微信客户端会定期检查最近使用的小程序；启动前已知更新或长时间未使用时可同步更新，阻塞启动；更新失败仍可启动本地较低版本。[微信：更新机制](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/update-mechanism.html)
- 未在启动前发现更新时，每次冷启动仍会异步检查并下载；当次继续用旧包，新包下次冷启动使用。`wx.getUpdateManager` 可在下载完成后提示重启应用。[微信：更新机制](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/update-mechanism.html)
- 管理后台可设置“优先使用本地版本”和“最低可用版本”。官方称正常情况下全量发布 24 小时后新版本覆盖 99% 以上用户；这是服务目标而不是强一致保证。[微信：更新机制](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/update-mechanism.html)
- 线上版本可以回退到上一版本或指定历史版本；官方接口最多保留最近发布或回退的 5 个版本，并对连续回退有限制。[微信：小程序版本回退](https://developers.weixin.qq.com/doc/oplatform/openApi/OpenApiDoc/miniprogram-management/code-management/revertCodeRelease.html)

### 7.2 支付宝 / IAP

- `UpdateManager` 是全局唯一的版本更新管理器；`onUpdateReady` 官方说明下载由客户端主动触发，成功下载后回调，`applyUpdate` 强制重启并切到最新版本。[支付宝/IAP：UpdateManager Overview](https://miniprogram.alipay.com/docs/miniprogram/mpdev/api_update_updatemanager_overview)、[支付宝/IAP：onUpdateReady](https://miniprogram.alipay.com/docs/miniprogram/mpdev/api_update_updatemanager_updateready)
- 支付宝官方开源 FAQ（页面中写明相关频率更新于 2019-02-18）描述：异步路径本次使用本地版本并查询、下次打开进入新版本；已加载到内存的包在关闭前不变化，用来避免新旧缓存错乱。由于日期较早，本文只采纳其“单次运行保持同一版本”这一设计意图，不把当时的半小时/一天频率当作 2026 年现状。[AlipayDocs/open-docs：小程序接入常见问题](https://github.com/AlipayDocs/open-docs/blob/main/support/%E6%94%AF%E4%BB%98%E5%AE%9D%E5%B0%8F%E7%A8%8B%E5%BA%8F/%E5%B8%B8%E8%A7%81%E9%97%AE%E9%A2%98/%E5%B0%8F%E7%A8%8B%E5%BA%8F%E6%8E%A5%E5%85%A5%E5%B8%B8%E8%A7%81%E9%97%AE%E9%A2%98.md)
- 当前国际版平台支持 Pilot Testing、按比例灰度和全量发布；灰度反馈不佳可以取消。平台权限模型中也列有 Version rollback，但本次未找到详细客户端回滚收敛协议。[支付宝/IAP：Release overview](https://miniprogram.alipay.com/docs/miniprogram/mp_lifecycle/release)、[支付宝/IAP：Member roles](https://miniprogram.alipay.com/docs-alipayconnect/miniprogram_alipayconnect/platform/merchant_member-role)

### 7.3 抖音

- 每次冷启动优先使用本地缓存包并异步检查；发现新版本后异步下载，默认下次冷启动应用，亦可使用 `getUpdateManager` 立即应用。[抖音：小程序运行时](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/runtime)
- 启动流程页进一步区分同步和异步下载：首次访问或包被清理时同步下载并阻塞；本地有包且 meta 更新时优先本地启动、异步更新。平台提到压缩、流加载、代码包复用和增量更新，但未公开其算法格式。[抖音：小程序启动流程](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/experience-optimization/launch/process)
- 控制台支持灰度/全量和版本回退；官方流程文档称线上重大缺陷可在几分钟内回退到上一版本。这里的“几分钟”是控制面完成回退，不等于所有客户端缓存瞬时一致。[抖音：小程序开发流程](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/introduction/develop-process/privacy-policy-process-guidelines)

### 7.4 百度

- 当前 UpdateManager 文档说明：宿主 App 在冷启动自动检查；发现新版后主动下载，下载完成触发 `onUpdateReady`，开发者可调用 `applyUpdate` 强制重启应用。[百度：`UpdateManager.applyUpdate`](https://smartprogram.baidu.com/docs/develop/api/open/UpdateManager-applyUpdate/)
- 百度官方 2018 年机制档案曾描述冷启动异步更新、过期时同步查询、宿主闲时预更新等策略。它非常有助于理解缓存设计，但 `maxAge` 等具体值属于历史记录，不能当成当前保证。[百度：智能小程序档案馆——小程序包更新](https://smartprogram.baidu.com/developer/article.html?id=NzA%3DAPP1F77158142AA8CA8EDF9E2B07DBCF68B)
- 官方开放 API 支持按包 ID 回滚，并明确提示调用成功后有一段延迟生效时间。[百度：授权小程序回滚包](https://smartprogram.baidu.com/docs/third/package/rollback/)

### 7.5 缓存一致性的共同设计

**官方事实的共同部分**：平台都把“检查更新/下载完成”和“切换当前运行版本”分开；UpdateManager 通常要求重启后应用。  
**合理推断**：宿主需要以 `(appId, appVersion, packageId/hash)` 一类复合键管理缓存，并在一次存活期固定版本快照，否则主包/分包跨版本混用会造成接口或模块不一致。具体缓存 key、LRU 策略、磁盘额度和淘汰阈值均未在上述官方资料中公开，不应写进业务契约。

## 8. 安全边界

### 8.1 能确认什么

- **平台控制代码供应链**：上传代码包、审核、发布、版本选择和下载由平台/宿主控制。支付宝明确说构建包会加签；微信和抖音明确说客户端下载后校验代码包。[支付宝 Mini Program 首页](https://miniprogram.alipay.com/home)、[微信启动流程](https://developers.weixin.qq.com/miniprogram/dev/framework/performance/tips/start_process.html)、[抖音启动流程](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/experience-optimization/launch/process)
- **运行时能力经客户端代理**：抖音明确说明逻辑层网络请求和双线程通信由客户端中转；各平台通过 JSAPI 暴露设备、网络、存储等能力，而非让业务 JS 直接拥有原生进程权限。[抖音启动流程](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/experience-optimization/launch/process)
- **重要逻辑仍应放服务端**：抖音安全指南明确提出最小权限、零信任、HTTPS 和敏感逻辑服务端化。[抖音：安全开发指南](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/security-requirements/security-development-guide)
- **客户端来源校验不等于包签名**：百度提供 `X-Swan-Token`/时间戳的业务接口来源校验，用于开发者服务器识别可信小程序请求；这保护的是小程序到业务服务端的请求，不是代码包供应链签名。[百度：安全开发指南](https://smartprogram.baidu.com/docs/develop/function/security_development/)
- **审核是另一层控制**：抖音 IDE 的审核预检会静态检查代码中的潜在审核风险，正式版本还经过平台审核。[抖音：审核预检](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/dev-tools/developer-instrument/quality/audits-pre-check)

### 8.2 不能从公开文档推出什么

- 微信的 MD5 用于包复用描述，不能据此宣称它是抗篡改签名；MD5 不是发布者身份认证协议。
- 除支付宝明确写明“包上加签”外，不能假定四家采用相同签名算法、证书链或密钥轮换方式。
- “代码被审核并打包”不等于业务数据安全。前端包可被观察、接口可被重放，AppSecret、支付验签私钥和核心授权判断不能放在小程序前端。
- 公开文档没有完整说明 CDN 鉴权 URL、传输加密之外的包加密、静态资源逐文件 hash、沙箱逃逸防护和设备侧反调试。这些需要安全白皮书、厂商确认或合规的黑盒验证。

## 9. 各平台关键差异摘要

| 维度 | 微信 | 支付宝 / IAP | 抖音 | 百度 |
|---|---|---|---|---|
| 公布的运行时细节 | 引擎、基础库、启动阶段很详细 | 本次官方资料主要到安全容器和包构建层 | 双线程、bridge、meta/CDN/校验最完整 | 双线程和平台引擎有说明 |
| 构建产物公开信息 | 主/分包；WXML/WXSS→视图 JS；Zstd、增量、MD5 复用 | 主/分包分别构建；明确包签名 | 主/分包；TTML/TTSS→视图 JS；压缩/流加载/复用/增量 | 主/分包边界、sourcemap；容器/压缩/签名细节较少 |
| 独立分包 | 支持 | 本次所查官方国际分包文档未说明 | 支持 | 支持 |
| 跳转触发下载 | 官方明确 | 官方称按资源访问加载 | 官方明确列出 | 官方明确 |
| 分包预下载 | 配置式 | 配置式 | 配置式 | 配置 + API |
| 更新 | 同步/异步两条路径，后台版本策略较细 | 客户端主动下包 + UpdateManager；中国端频率资料较旧 | 本地优先、异步下载、下次冷启动 | 冷启动自动检查/下载 + UpdateManager；详细缓存文章较旧 |
| 回滚 | 指定历史版本，最近 5 个等约束 | 平台有 rollback 权限与灰度取消 | 控制台回退上一版本 | 按 package ID 回滚，有延迟 |

## 10. 还需要继续调研什么

按对架构决策的影响排序：

1. **线上包的真实边界与可复现产物**：同一源码在 IDE 预览包、体验包、正式包是否二次编译？平台是否做 tree-shaking、资源去重、JS 转译、混淆？应对四个平台构造同一最小项目，记录上传前的 IDE 构建报告、包尺寸和 sourcemap，避免通过非法拆包研究私有格式。
2. **路由等待状态机**：跨包下载时路由 API 的 `success` 究竟发生在“接受路由”“包下载完”“页面 onLoad”哪个点？下载失败、超时、取消、连续点击、后台切前台时如何处理？官方文档对页面栈很细，对下载与路由回调的精确交错仍不足。
3. **缓存与淘汰**：代码包的磁盘额度、LRU/TTL、主包和分包是否独立淘汰、宿主升级后是否清缓存、低存储设备策略。这直接影响“预下载能否命中”，公开文档没有稳定保证。
4. **增量更新协议**：基于整包还是分包生成 delta；失败后如何原子回退；delta 与完整包如何校验；跨多个旧版本是否直达。这在微信/抖音只公开到“支持增量更新”。
5. **版本一致性**：灰度期间主包、分包、插件、动态库如何锁定版本；回滚后已缓存新分包是否清除；后端 API 如何同时兼容 N/N-1/灰度版本。业务设计应默认多版本长期共存。
6. **基础库本身的下发**：基础库随宿主还是可动态更新、基础库灰度与回滚、最低版本策略、宿主多版本差异。微信明确存在广泛基础库分布，其他厂商也需建立兼容矩阵。
7. **插件、动态库、分包异步化**：这些是主/分包之外的独立下载单元，可能拥有独立版本、缓存和审核链路，应另做专题，否则“代码包模型”仍不完整。
8. **跨小程序跳转**：目标版本选择、目标包预热、返回栈、来源校验、extraData 大小/安全、开发版联调权限。百度的目标包预下载 API 说明各家差异可能很大。
9. **渲染后端差异**：微信 Skyline、各家 WebView/原生组件、同层渲染和原生组件覆盖规则，会改变路由动画、页面复用与性能模型。
10. **安全验证**：包签名/证书、业务域名白名单、JSAPI 权限、服务端鉴权、隐私 API、审核静态扫描、sourcemap 保管应拆成威胁模型；不要把“宿主校验包”当作业务接口鉴权。
11. **可观测性**：分别采集 meta、包下载、校验、注入、路由、首帧、可交互时间；确认官方 performance entry 是否能区分主包/分包和缓存命中。
12. **失败与灾备**：CDN 不可达、校验失败、磁盘满、回滚版本不可用、最低可用版本阻断、灰度版本后端不兼容时的用户表现与兜底页。

## 11. 建议的验证实验

建立四个结构相同的最小程序：

- 主包：首页、Tab 页、公共模块；
- 普通分包 A：一个页面和独有资源；
- 普通分包 B：引用公共模块并尝试跨包引用；
- 独立分包 C：微信/抖音/百度启用，支付宝按其目标宿主能力调整；
- `preloadRule`：首页预载 A，A 页预载 B；
- 每个 App/Page 生命周期、路由 API 回调、网络状态、版本号、启动场景统一打点。

至少跑这些矩阵：首次冷启动、热启动、二次冷启动、清包缓存、只清数据缓存、Wi-Fi/蜂窝/断网、主包→未缓存分包、分包→分包、独立分包直达→主包、发布 N+1 后第一次/第二次冷启动、下载中杀进程、灰度、回滚。观测必须优先使用厂商性能面板、官方 Performance API、IDE 包分析和生命周期日志；抓包/设备文件观察仅用于合规黑盒验证，并明确标注为“观察结果”而非平台承诺。

## 12. 对自研小程序容器的直接启示（推断）

如果目标是自研类似容器，最小可行架构至少需要：

1. 版本元数据服务：`appId → release channel → version → package manifest`；
2. 构建服务：稳定地产生主包/分包，计算内容 hash，生成 sourcemap；
3. 发布控制面：审核、灰度、全量、最低可用版本、回滚；
4. CDN 与包管理器：断点/并发下载、hash/签名校验、原子安装、缓存淘汰、delta 失败回完整包；
5. Runtime：JS 引擎、渲染层、bridge、JSAPI 权限和域名策略；
6. Router：页面栈 + package resolver，能够在路由提交前完成目标包准备，且处理并发导航与下载失败；
7. 版本快照：一次运行锁定主包、分包、插件的兼容组合；
8. 可观测性：把 meta、下载、校验、安装、注入、路由、渲染分阶段计时；
9. 安全供应链：发布者签名、平台签名/证明、密钥轮换、服务端鉴权、隐私和审核。

这里是从四家公开机制抽象出的设计要求，不表示任何一家内部实现恰好采用这些类名或服务拆分。
