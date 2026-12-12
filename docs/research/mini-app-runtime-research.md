# 小程序动态下发、打包、路由与按需下载原理调研

> 调研日期：2026-08-26  
> 范围：微信小程序为主，横向参考支付宝小程序、抖音小程序、百度智能小程序、快应用和 W3C MiniApp 草案；最后映射到本仓库的 Flutter Dart Dynamic Modules（DDM）实验。
>
> 厂商官方资料的逐项证据、历史资料时效说明和事实/推断边界，见[官方资料证据附录](./mini-app-runtime-official-sources.md)。

> 文档状态（2026-10-28）：本文保留 2026-08-26 的行业调研及当时仓库实验快照，第 10 节的能力缺口和后续建议不代表当前实现。现有 SDK 已支持独立下载、校验和缓存 `.fma`，示例宿主不内置这些动态包；当前能力与运行入口见 [SDK README](../../pkgs/mini_app_sdk/README.md)、[构建工具文档](../../pkgs/mini_app_tool/README.md)和 [根 README](../../README.md)。

## 1. 结论先行

小程序的本质不是“网页套壳”，也不是“原生 App 动态安装另一套原生代码”，而是：

1. 宿主 App 内置一个版本化的**小程序基础库/运行时**，掌握 JS 执行、视图渲染、路由、网络、权限和原生能力桥接。
2. 开发者上传的是受平台约束的 DSL 工程；平台构建或开发者工具构建后，形成**配置 + 逻辑层代码 + 视图层代码 + 静态资源**的版本化代码包。
3. 代码包先经过平台上传、审核、发布，再由宿主从平台元数据服务和 CDN 获取；不是小程序自行从开发者服务器拉任意代码。
4. 运行时通常把应用拆成主包和若干分包。首次进入只准备启动页面依赖的包；路由进入未缓存分包时，宿主先下载和校验该分包，再注入代码并创建页面。
5. “下载包”“把包内代码注入 JS/视图运行时”“实例化目标页面”是三个不同阶段。按需注入只能减少第二阶段工作，不等于没有下载代码包。
6. 新业务版本与宿主运行时版本独立演进。客户端会缓存旧代码包；冷启动时采用同步或异步检查，下载完成后通常在下一次冷启动生效，也可通过 `UpdateManager` 请求重启应用新版本。
7. 微信公开文档披露了代码包 CDN 下载、校验、本地缓存、Zstandard 压缩、增量更新、MD5 包复用和 QUIC/HTTP/2；但没有把生产 `.wxapkg` 二进制格式承诺为公开稳定 ABI。
8. 如果目标是给 Flutter App 自建类似能力，技术问题只是其中一半。iOS 的动态代码政策是首要约束；“微信能做”不代表普通 App 使用 Dart 字节码动态增加功能也能过审。

## 2. 需要先区分的六个概念

| 概念 | 含义 | 典型变更方式 |
| --- | --- | --- |
| 宿主 App | 微信、支付宝、抖音、百度 App 或快应用平台 | App Store/应用市场更新 |
| 基础库/运行时 | JS 引擎适配、框架、组件、API 桥、路由等 | 随宿主或由宿主受控更新 |
| 业务代码包 | 某个小程序的逻辑、模板、样式、配置、资源 | 平台审核发布后动态下发 |
| 主包/基础包 | 启动页、Tab 页、公共代码和公共资源 | 启动或进入普通分包时准备 |
| 分包 | 某组页面及其私有逻辑和资源，是下载单元 | 路由、预下载或异步引用触发 |
| 页面模块 | 路由对应的页面 JS、结构、样式和组件 | 包已就绪后注入/实例化 |

这里最容易误解的是：**业务包动态下发不等于基础库热更新，也不等于原生机器码热更新**。平台可以让一份内置运行时解释或执行新业务包，同时把能力限制在审核过的 JSAPI、组件和权限集合内。

## 3. 通用运行架构

### 3.1 逻辑层和视图层分离

微信把逻辑层称为 AppService：开发者 JS 在 JavaScript 引擎中运行，处理数据和事件，通过宿主桥接调用微信能力；它不是浏览器上下文，没有 `window`、`document`。视图层使用 WXML/WXSS/WXS 描述结构、样式和轻量视图逻辑。逻辑层把数据发送到视图层，视图层把用户事件传回逻辑层。参见微信官方的[逻辑层](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/)、[视图层](https://developers.weixin.qq.com/miniprogram/dev/framework/view/)和[运行环境](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/env.html)。

微信当前公开的主要环境是：

| 平台 | 逻辑层 | 视图层 |
| --- | --- | --- |
| iOS/iPadOS/macOS | JavaScriptCore | WKWebView |
| Android | V8 | 微信 XWeb（Chromium 内核） |
| Windows | Chromium 内核 | Chromium 内核 |

抖音也公开了相同的大框架：iOS 使用 JavaScriptCore + WKWebView，Android 使用 V8 + Mobile Chrome；逻辑线程和多个视图 WebView 之间经客户端异步中转。参见抖音官方[小程序运行时](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/runtime)和[小程序启动流程](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/experience-optimization/launch/process)。支付宝同样采用逻辑层/视图层和数据绑定模型，并公开 iOS JavaScriptCore、Android V8 的差异，参见其[框架概览](https://miniprogram.alipay.com/docs/miniprogram/mpdev/framework_overview)和[JavaScript Engine](https://miniprogram.alipay.com/docs/miniprogram/mpdev/framework_mini-program-javascript-engine)。

### 3.2 为什么要分层

这个架构同时解决四件事：

- **安全隔离**：业务 JS 不能直接拿浏览器 DOM 或系统能力，敏感能力只能通过受控 JSAPI。
- **跨平台**：同一份业务 DSL 可以落到不同 JS 引擎、WebView 或 Native/Skyline 渲染器。
- **动态分发**：运行时稳定，业务包可以独立审核、缓存、更新。
- **性能治理**：宿主可以预热进程/JS 引擎/WebView，缓存编译结果，控制代码注入和页面生命周期。

W3C MiniApp Lifecycle 草案也把这种形态概括为：View layer 与 Logic layer 分离，逻辑层负责事件、API 和生命周期，视图层负责 Web 或 Native 混合渲染。注意它仍是工作草案，不能当作微信的实现规范。参见 [W3C MiniApp Lifecycle](https://www.w3.org/TR/miniapp-lifecycle/)。

## 4. 从源码到线上代码包

### 4.1 开发态源码

微信原生项目的核心输入是：

- `app.json` 和页面 JSON：路由、窗口、组件依赖、分包和预下载规则；
- `.js`：App、Page、Component 和业务逻辑；
- `.wxml`：页面/组件结构模板；
- `.wxss`：全局和局部样式；
- `.wxs`、图片、字体等其他资源。

微信官方[代码构成](https://developers.weixin.qq.com/miniprogram/dev/framework/quickstart/code.html)明确描述了上述四类主要文件。支付宝对应 `JS + AXML + ACSS + JSON`，抖音对应 `JS + TTML + TTSS + JSON`。

### 4.2 编译和打包做了什么

从官方启动流程和公开反编译结果，可以把构建阶段理解为：

1. 读取 `app.json`，建立页面表、Tab 表、分包表和组件依赖图；
2. 校验跨包引用、文件白名单、包大小、权限和兼容性；
3. 转译 ES 语法、TypeScript 或构建插件输入；
4. 把逻辑层 JS 转成运行时可加载的模块集合；
5. 把 WXML/WXSS 编译成视图层可执行的 JavaScript/结构描述；
6. 压缩、去除无关文件、处理资源并按主包/分包边界输出；
7. 生成版本、摘要和发布元数据，上传平台；
8. 平台审核并发布为全量或灰度版本。

其中第 5 点有微信官方直接证据：官方[小程序启动流程](https://developers.weixin.qq.com/miniprogram/dev/framework/performance/tips/start_process.html)写明，开发者的 WXSS 和 WXML 会编译成 JavaScript，注入视图层；逻辑层和视图层注入并行进行。抖音也写明 TTML/TTSS 会编译成 JavaScript 注入视图层。

微信官方发布流程是“预览 → 上传代码 → 提交审核 → 发布”，开发者工具预览时会自动打包并上传代码，线上支持全量发布和分阶段/灰度发布，参见[小程序协同工作和发布](https://developers.weixin.qq.com/miniprogram/dev/framework/quickstart/release.html)。CI 可使用官方 [`miniprogram-ci`](https://developers.weixin.qq.com/miniprogram/dev/devtools/ci.html)完成预览、上传和构建 npm。

支付宝在官方 [How it works](https://miniprogram.alipay.com/home) 中进一步明确：DSL 文件经 compilation/construction 形成 package，并在包上增加用于安全验证的 signature。其他厂商即使公开写了“校验代码包”，也不能在没有文档的情况下推断其采用与支付宝相同的签名算法或证书链。

### 4.3 逻辑产物与物理容器

从平台稳定契约看，应该依赖的是这些**逻辑内容**：

```text
manifest/config
logic bundle(s)
view bundle(s)
static assets
package/version metadata
integrity/signature metadata
```

微信生产缓存常被观察为 `.wxapkg`。第三方逆向资料显示，历史格式包含头、文件索引、数据区，包内常见 `app-config.json`、`app-service.js`、`page-frame.html` 或相近视图产物；WXML/WXSS 已不再是原始源码形态。可参考开源逆向项目的 [`DETAILS.md`](https://github.com/threecha/wxappUnpacker/blob/main/DETAILS.md)。

但必须加三条边界：

- 这不是腾讯承诺的公开规范；字段和加密方式可随客户端改变。
- PC、Android、iOS 缓存形态可能不同，缓存包还可能额外加密。
- 逆向只能用于理解自有或获授权的包，不能作为生产兼容协议。

W3C 的 [MiniApp Packaging](https://www.w3.org/TR/miniapp-packaging/) 草案则定义了 ZIP 容器、`manifest.json`、`app.js`、页面资源和可选签名块；它是一个通用标准化方向，**不是微信 `.wxapkg` 格式说明**。快应用有更明确的公开产物：整包 `.rpk`，启用分包后生成 `.rpks`，内部包含基础包和 `.srpk` 分包；发布包带 release 签名。参见快应用[分包加载](https://doc.quickapp.cn/framework/subpackage.html)、[打包](https://doc.quickapp.cn/ide/package.html)和[命令行构建](https://doc.quickapp.cn/ide/cli.html)。

## 5. 动态下发链路

### 5.1 不是业务服务器直发代码

典型线上链路如下：

```text
开发者源码
  → 开发者工具/CI 编译打包
  → 平台上传
  → 审核、版本管理、灰度/全量发布
  → 元数据服务（可用版本、最低版本、包地址、摘要）
  → CDN（主包、分包、插件包、增量包）
  → 宿主下载、校验、缓存、原子切换
  → 基础库注入逻辑/视图代码并运行
```

这样平台才能在动态性之外继续控制：代码审核、能力权限、内容治理、灰度、封禁、最低可用版本和回退。

### 5.2 微信官方披露的传输优化

微信[小程序启动流程](https://developers.weixin.qq.com/miniprogram/dev/framework/performance/tips/start_process.html)对“代码包准备”给出了相当具体的实现：

- 根据访问页面和版本获取代码包地址；
- 从 CDN 下载主包、分包或插件包并校验；
- 本地缓存代码包；
- Zstandard 压缩；
- 版本更新时可下载增量包；
- 以每个代码包的 MD5 判断包是否可复用；
- 优先 QUIC 和 HTTP/2，并预先建立 CDN 连接；
- 下载不仅发生在启动，也可由页面跳转、预下载和分包异步化触发。

这解释了“动态下发”为什么可以快：不是每次全量拉整包，而是多级缓存 + 包粒度复用 + 增量更新 + 并行准备。

## 6. 主包、分包、独立分包和异步分包

### 6.1 普通分包

微信通过 `app.json.subPackages`/`subpackages` 声明分包根目录、页面和可选入口文件。配置目录以外的内容进入主包；TabBar 页面必须在主包；普通分包可依赖主包和自己，默认不能同步依赖其他分包。参见微信[使用分包](https://developers.weixin.qq.com/miniprogram/dev/framework/subpackages/basic.html)。

微信官方[分包加载](https://developers.weixin.qq.com/miniprogram/dev/framework/subpackages.html)明确说明：默认下载主包并启动主包页面；进入分包页面时，客户端下载对应分包，完成后再展示。调研日文档列出的限制是所有分包合计不超过 30 MB、单个主包/分包不超过 2 MB，具体上线前应重新核对，因为额度会变。

### 6.2 独立分包

独立分包可以在没有主包的情况下启动，适合扫码直达、活动页等路径。代价是不能依赖主包的 JS、模板、样式和组件；从独立分包启动时，主包的 `App` 还不存在。用户随后进入主包/普通分包页面，客户端才下载主包。参见微信[独立分包](https://developers.weixin.qq.com/miniprogram/dev/framework/subpackages/independent.html)。

### 6.3 预下载

`preloadRule` 以“进入某页面”为触发点，指定要预下载的分包以及 `wifi`/`all` 网络条件。它把下载从“真正点击目标路由时”提前到上一个页面停留期，以空间和流量换跳转延迟。微信暂时只支持配置式预下载，不提供任意调用 API，参见[分包预下载](https://developers.weixin.qq.com/miniprogram/dev/framework/subpackages/preload.html)。支付宝和抖音也采用高度相似的 `subPackages + preloadRule` 模型，参见支付宝[分包加载](https://miniprogram.alipay.com/docs/miniprogram/mpdev/basic_capabilities_subpackage_loading)和抖音[分包预下载](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/basic-ability/subpackages/preload)。

### 6.4 分包异步化

跨包依赖不再一定阻塞整页：

- 跨包组件可以先渲染 `componentPlaceholder`，目标包下载后替换真实组件；
- JS 可用回调或 `require.async()` 异步获取；
- 加载失败可用 `wx.onLazyLoadError` 等接口观测。

参见微信[分包异步化](https://developers.weixin.qq.com/miniprogram/dev/framework/subpackages/async.html)。这里体现了很重要的架构选择：**路由、UI 占位和代码依赖都必须能表达“模块尚未就绪”这一中间状态。**

## 7. 路由跳转时究竟发生什么

### 7.1 路由表和页面栈

`app.json.pages` 和 `subPackages[].pages` 本质上构成静态路由表。路由 API 操作的是受框架维护的页面栈：

| 操作 | 页面栈 | 目标约束 |
| --- | --- | --- |
| `navigateTo` | 当前页隐藏，新页入栈 | 非 Tab 页 |
| `redirectTo` | 当前页销毁，新页替换栈顶 | 非 Tab 页 |
| `navigateBack` | 弹出并销毁若干页 | 返回已有页 |
| `switchTab` | 清理普通页并切到唯一 Tab 实例 | Tab 页 |
| `reLaunch` | 销毁全部页面，创建目标页 | 任意已声明页 |

微信现行路由模型还有“悬垂 Tab 页面”和路由事件排队。一个路由 API 返回 success，只代表框架已确定执行，页面创建和展示不保证此刻已经完成。参见微信[页面路由](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/route.html)。支付宝和抖音也公开了同类页面栈模型，参见支付宝 [`getCurrentPages`](https://miniprogram.alipay.com/docs/miniprogram/mpdev/framework_page_getcurrentpages)和抖音[页面路由](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/miniapp-framework/logic-layer/page-path)。

### 7.2 进入分包页面的完整状态机

以 `navigateTo('/packageA/pages/detail?id=1')` 为例，可把宿主行为抽象成：

```text
1. 解析 URL
   - 规范化 path/query
   - 检查页面是否在 manifest/app.json
   - 检查 Tab/非 Tab、栈深和页面封禁等规则

2. 路由表定位下载单元
   - 主包页：主包
   - 普通分包页：主包 + packageA
   - 独立分包页直启：packageA

3. Package Resolver 检查当前版本缓存
   - 命中且校验有效：跳过网络
   - 未命中：获取 CDN 地址 → 下载 → 校验 → 解压/映射 → 原子写缓存
   - 若预下载已完成：直接复用

4. Package Loader 注入
   - 注册包内逻辑模块
   - 注入目标页所需视图代码/样式
   - 执行分包 entry（如配置）
   - 解析插件、自定义组件和跨包异步依赖

5. Router 提交页面切换
   - 按 navigateTo/redirectTo/switchTab 修改页面栈
   - 构造 Page/Component 实例
   - 触发 onLoad/onShow
   - 发送首屏数据到视图层
   - 首次渲染后触发 onReady

6. 失败处理
   - 无网络/校验失败/空间不足/包被清理/版本不兼容
   - 路由失败页、重试、保持旧页或异步组件占位
```

官方没有公开微信 Router 内部类名，以上组件名是依据官方流程做的架构抽象；下载、校验、注入和生命周期顺序有官方文档支持。

### 7.3 路由下载的几个关键细节

- **不是每次跳转都下载**：同一版本包缓存命中时只有注入/建页成本。
- **返回一般不下载**：`navigateBack` 返回已存在页面实例；即使页面重建，只要包缓存还在也无需网络。
- **普通分包依赖主包**：从普通分包路径冷启动，需要主包和目标分包；独立分包可只下自己。
- **预下载消除的是网络等待**：不一定消除解压、校验、注入和页面首渲染耗时。
- **按需注入消除的是无关代码注入**：微信 `lazyCodeLoading: "requiredComponents"` 会延后无关页面和组件代码，但包仍可能已下载。参见官方[代码注入优化](https://developers.weixin.qq.com/miniprogram/dev/framework/performance/tips/start_optimizeB.html)。
- **路由 success 不是页面 ready**：业务若要测“用户可见”，应以 `onReady`、首帧/FMP/LCP 等指标为准。

## 8. 版本检查、更新、回滚和一致性

微信更新分两类：

- **同步更新**：首次访问、平台已提前发现更新、长期未使用或最低版本约束等情况下，检查/下载会阻塞启动；失败时在允许的情况下仍可打开本地旧版本。
- **异步更新**：每次冷启动都可异步检查。发现新版本后在后台下载，当次仍运行旧包，下次冷启动应用；业务可通过 `wx.getUpdateManager()` 在下载完成后提示并调用 `applyUpdate()` 重启。

微信管理后台还有“优先使用本地版本”和“最低可用版本”；官方给出的正常预期是全量发布 24 小时后覆盖 99% 以上用户。参见微信[小程序更新机制](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/update-mechanism.html)。

支付宝、抖音和百度都有对应 UpdateManager。支付宝文档特别强调：已经装入内存的包在应用关闭前不混入新版本，避免新旧缓存混用；参见支付宝[更新机制](https://miniprogram.alipay.com/docs/miniprogram/platform/update_mechanism)和 [`UpdateManager`](https://miniprogram.alipay.com/docs/miniprogram/mpdev/api_update_updatemanager_overview)。其中更新机制页面已标为 deprecated，应把它当作历史设计证据，而不要把页面中的检查周期当成 2026 年承诺。抖音每次冷启动优先用本地包并异步检查，参见[小程序运行时](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/runtime)。百度的 [`UpdateManager.applyUpdate`](https://smartprogram.baidu.com/docs/develop/api/open/UpdateManager-applyUpdate/)也明确由宿主在冷启动检查并主动下载。

控制面回滚与客户端收敛也必须区分：后台完成回滚不代表所有客户端立即清掉新包。微信提供[线上代码版本回退 API](https://developers.weixin.qq.com/doc/oplatform/openApi/OpenApiDoc/miniprogram-management/code-management/revertCodeRelease.html)，百度也提供[按包回滚](https://smartprogram.baidu.com/docs/third/package/rollback/)，但客户端何时检查、旧缓存是否仍可启动，仍受各自更新机制控制。

一个自建系统至少需要下列一致性键：

```text
appId
release/channel
appVersion
packageName
packageVersion/contentHash
runtimeMinVersion/runtimeMaxVersion
hostApiAbiVersion
backendSchemaVersion
signature/keyId
rollout cohort
```

切换版本应采用“完整下载 → 完整校验 → 写入临时槽 → 原子切 active pointer”，不能边下边覆盖当前可用包。回滚应回到一个已知完整、签名有效、与宿主 ABI 兼容的版本。

## 9. 平台横向比较

| 平台 | 源码/视图 DSL | 运行模型 | 分包与路由下载 | 更新 | 可观察产物 |
| --- | --- | --- | --- | --- | --- |
| 微信 | JS/WXML/WXSS/JSON | AppService JS + View；iOS JSC/WKWebView，Android V8/XWeb | 主包、普通/独立分包、预下载、异步分包；进入未缓存分包先下载 | 同步/异步检查 + UpdateManager | 生产缓存常见 `.wxapkg`，物理格式非公开稳定规范 |
| 支付宝 | JS/AXML/ACSS/JSON | 逻辑/视图分离；iOS JSC、Android V8 | `subPackages` + `preloadRule`，分包按需；旧 SDK 可构建整包兼容 | 默认/异步/同步模式 + UpdateManager | 文档强调平台分别构建主包和分包 |
| 抖音 | JS/TTML/TTSS/JSON | 逻辑线程 + 多 WebView；宿主桥接 | 普通/独立分包、预下载、异步分包；无预加载时跳转下载 | 冷启动本地优先、异步更新 + UpdateManager | TTML/TTSS 编译成 JS 注入视图层 |
| 百度 | JS/SWAN/CSS/JSON | 宿主基础库 + 逻辑/视图模型 | 官方能力形态与主流小程序接近 | 冷启动检查、主动下载 + UpdateManager | 公开资料更偏 SDK/工具与更新 API |
| 快应用 | JS/UX/CSS/manifest | 厂商系统级快应用平台 | 基础包 + 分包；优先下基础包和目标页包，其他包后台预加载 | 厂商平台管理 | `.rpk`；分包构建 `.rpks`，内部 `.srpk`，release 签名 |

共同内核非常稳定：**声明式 manifest 路由 + 受控运行时 + 逻辑/视图分层 + 包缓存 + 按路由准备模块 + 页面栈 + 版本化更新**。各家的主要差异在渲染器、包格式、独立分包/异步分包能力、大小限制、预下载策略和宿主 JSAPI。

## 10. 对当前 Flutter DDM 项目的启示

本节记录调研时点的 DDM demo：Flutter 宿主已经可以加载 Dart bytecode 模块，模块能调用宿主 API、返回 Widget，甚至维护 `StatefulWidget` 状态。当时模块仍作为 App assets 随包发布，尚未构成完整的“线上小程序平台”；后续 `.fma` 独立下发与 SDK 实现见上述现行文档。

基于这些结论形成的具体框架方案见[《基于 Flutter DDM 的小程序框架实现方案》](flutter-ddm-mini-app-framework-design.md)。

### 10.1 能直接借鉴的部分

- `dynamic_interface.yaml` 可以类比小程序 JSAPI/组件白名单，是宿主与动态模块之间的 ABI。
- `feature_*.bytecode` 可以类比分包，但还需要 manifest、版本、哈希、签名和依赖描述。
- `loadModuleFromBytes` 可以类比 Package Loader，但上层还缺下载状态机、缓存、回滚和路由门禁。
- Flutter Router 可以维护声明式路由表；目标模块未就绪时先显示 loading/skeleton，完成后再提交路由。
- 主包只保留 Shell、路由、下载器、校验器、核心 UI/API；低频 Feature 变为模块。

### 10.2 不能直接照搬的部分

- 微信拥有平台审核、宿主控制、内容治理和系统级分发地位；普通 Flutter App 没有这些默认豁免。
- 微信业务代码受限于 JSAPI/组件模型；DDM 若暴露过宽的 Flutter/Dart API，动态代码几乎拥有宿主全部权限。
- 微信的包格式、CDN、增量更新和缓存系统已被宿主深度集成；当时本项目只有字节码加载原语。
- DDM 的 dynamic interface 会影响宿主 tree shaking 和包体，宽接口还会扩大攻击面与兼容面。

### 10.3 应用商店政策风险

Apple 当前 [App Review Guidelines 2.5.2](https://developer.apple.com/app-store/review/guidelines/)规定，App 不得下载、安装或执行会引入或改变功能的代码。远程 DDM 字节码显然需要在正式投入前获得专项合规判断；“它是解释执行而非机器码”不自动消除风险。

Google Play 的[设备和网络滥用政策](https://support.google.com/googleplay/android-developer/answer/16559646?hl=en)禁止从 Play 之外下载 DEX/JAR/SO 等可执行代码，但对在 VM/解释器中运行并间接访问 Android API 的代码有例外，同时要求动态加载的解释代码不能促成其他政策违规。Android 官方仍明确提示远程动态代码具有篡改和数据外泄风险，建议避免或使用可信源、完整性校验和代码签名，参见[Dynamic Code Loading](https://developer.android.com/privacy-and-security/risks/dynamic-code-loading)。

更低风险的替代路径是：

- iOS 优先考虑数据/资源动态化、服务端驱动 UI，或由 App Store 管理的资源机制；
- Android 若目标是减少初装包而不是绕过审核，优先考虑 [Play Feature Delivery](https://developer.android.com/guide/playcore/feature-delivery) 的 on-demand dynamic feature；
- 真正远程下发解释代码时，把能力限制、签名、审核、灰度、kill switch 和审计当成产品基础设施，而不是下载器附加功能。

## 11. 还需要继续调研什么

### P0：决定方案是否能上线

1. **iOS/Google Play 合规边界**：拿当前 DDM bytecode、宿主 API 暴露范围、模块发布流程做一次书面合规评审；区分资源更新、Server-Driven UI、脚本解释和功能代码下载。
2. **安全模型**：模块能否读文件、发任意网络请求、调用 MethodChannel、反射/动态调用；如何做 capability token、域名白名单、权限最小化和敏感 API 审批。
3. **签名与信任根**：选择 Ed25519/ECDSA，manifest 与每个包都签名；支持 key rotation、撤销、时间戳、防降级和重放保护。仅比较 MD5 不足以证明来源可信。
4. **宿主 ABI**：为 dynamic interface 设计 semver、兼容窗口、feature negotiation 和废弃周期；CI 必须验证“模块 × 宿主版本”矩阵。
5. **原子更新与回滚**：A/B 包槽、完整性校验、崩溃自动回退、最低可用版本、灰度 cohort、紧急 kill switch。

### P1：决定体验和维护成本

6. **包图优化**：公共依赖放主包还是复制到分包；分析重复率、主包膨胀、tree shaking 保留成本和独立分包收益。
7. **路由-下载状态机**：离线、超时、取消、并发跳转、同包请求合并、前后台切换、磁盘满、校验失败、页面销毁后的任务归属。
8. **缓存策略**：总配额、LRU/价值评分、当前/上一稳定版本保留、内容寻址去重、清理后的恢复、加密静态存储。
9. **预取策略**：静态 `preloadRule`、Wi-Fi/蜂窝限制、用户路径预测、后台任务限制、流量预算和误预取率。
10. **增量更新**：整包、文件级 CAS、bsdiff/zstd patch 的收益与失败回退；必须先保证原子性和可观测性。
11. **可观测性**：route requested、cache hit、download start/end、verify、unpack、inject、first frame、ready；按包版本和宿主版本上报 P50/P95/P99、失败率、回滚率。
12. **版本一致性**：动态模块与后端 API/schema 同时灰度时，如何避免新模块落到旧后端或旧模块访问新协议。

### P2：验证实现细节

13. **微信自有样例实测**：制作主包、普通分包、独立分包、预下载、`require.async` 样例；在真机分别测试首次、缓存、离线、更新和跳转，记录性能面板与 vConsole 日志。
14. **包产物实验**：只分析自己构建和授权的包，比较开发/体验/正式版本、主包/分包文件内容、压缩比和版本差异；不要把逆向格式当协议。
15. **Flutter DDM 远程原型**：先做内部/企业分发 POC，补 manifest、签名、缓存、路由 loading、A/B 回滚，再评估是否值得走商店合规路线。
16. **基准对照**：静态 Flutter、DDM assets、远程整包、远程增量包四组对比首装大小、冷启动、首次路由、二次路由、内存、崩溃率。

## 12. 推荐的下一阶段验证计划

### 在本仓库做安全的 DDM Loader POC

- 先不接公网，使用本地 HTTP 测试服务器模拟 CDN。
- manifest 至少包含 `moduleId/version/hash/signature/size/entry/hostApiVersion/routes/dependencies`。
- 实现临时下载、SHA-256、数字签名验证、原子落盘、两版本保留和回滚。
- Router 在模块未就绪时展示明确的 loading/error/retry，而不是直接调用 loader。
- 默认只暴露窄 dynamic interface，验证 API 缺失和 ABI 不兼容的错误路径。

## 13. 证据等级和待确认边界

- **高置信**：逻辑/视图双层、源码类型、主/分包规则、路由栈、跳转触发分包下载、缓存/同步异步更新、WXML/WXSS 编译为 JS、微信传输优化；均有官方文档。
- **中置信**：将内部实现抽象为 Package Resolver/Loader/Router 状态机；与官方行为一致，但类名和线程细节不是公开接口。
- **低置信且不可依赖**：`.wxapkg` 的具体头部、内部文件名、桌面端加密算法；来自逆向项目，可能随版本和平台变化。
- **需要专项确认**：远程 Flutter DDM 在不同商店、地区和业务类别下的审核可接受性；不能只靠公开条款做最终上线判断。

## 14. 按需补充真机验证

- 先通过官方文档和已有技术资料确认主包、普通分包、独立分包和异步组件的加载行为。
- 只对文档未说明或资料相互冲突的行为制作最小微信样例。
- 需要与 Flutter DDM 做定量对比时，再记录“点击 → 下载完成 → 注入完成 → `onLoad` → `onReady`”时间线。
- 弱网、断网、缓存淘汰、真实包大小和失败表现作为后续性能与稳定性验证项。
