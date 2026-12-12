# Flutter DDM Mini App MVP 与主流小程序的差异

> 调研日期：2026-09-02
>
> 对比对象：调研时已经落地的 Flutter DDM MVP，与微信、支付宝、抖音、百度智能小程序及快应用的公开方案。
>
> 口径：只把仓库中的真实实现算作“已有”；设计文档中的设想不算已经完成。本文接受“DDM bytecode 可以动态下发和执行”为前提，不重新调研 DDM 官方代码，也不讨论 route 的声明格式。
>
> 文档状态（2026-10-28）：本文是早期 MVP 的能力快照及后续讨论记录。“当前”“已有”“缺失”和“待确认”均指调研或补充记录时点，不作为现行 SDK 契约或本轮实施的待确认清单。现行接入与能力见 [SDK README](../../pkgs/mini_app_sdk/README.md)，构建与服务端边界见 [构建工具文档](../../pkgs/mini_app_tool/README.md)，目录和运行入口见 [根 README](../../README.md)。
>
> 代码证据中的 `ddm_demo/` 是原仓库目录，以下以代码文本保留历史路径及当时的类型名称；这些路径和类型不保证在现行实现中存在，不将它们机械映射为新实现的源码证据。

## 结论

调研时的 MVP 已经证明了小程序平台最底层的一条纵向链路：

```text
release 元数据
  → 下载完整 .fma
  → hash / manifest 签名 / payload 校验
  → 原子缓存
  → DDM 加载
  → 页面实现注册
  → Flutter Widget 挂载
  → session 锁定版本
  → 新 session 更新或回退
```

现行运行与验收入口见 [宿主示例 README](../../examples/mini_app_host/README.md) 与 [test_mini_app_mvp.sh](../../examples/mini_app_host/tool/test_mini_app_mvp.sh)。下文保留历史比较：当时的实现已经不只是一个 DDM loader demo，但离微信、支付宝等“完整小程序平台”还差三层：

1. **稳定运行时契约**：生命周期、页面栈、宿主 API、权限、资源和私有存储。
2. **可信执行边界**：生产签名、发布身份、能力隔离、故障隔离和版本兼容策略。
3. **平台控制面**：分包/CDN、灰度、审核、回滚策略、开发工具、监控和运营治理。

最大的差异不是某一个缺失 API，而是执行模型：主流小程序把业务限制在“JS/DSL + 受控组件和 JSAPI”中；当前 DDM 模块直接构造 Flutter Widget，并与宿主共享一个 UI isolate、heap 和 Widget tree。这个差异可以是第一方业务场景下的优势，但必须尽早明确它不是第三方沙箱。

因此后续方向不是把 Flutter DDM 补成“传统小程序”，而是选择性对齐已经被主流方案验证的治理机制：底层自动选版与回退、统一模块协议、session 生命周期、资源归属和 capability 收口。

## 分级说明

- **尽早定架构**：会固化包协议、SDK、信任边界或版本模型；更多小程序接入后再改代价很高。
- **可后补**：当前 seam 足以演进，先用数据确认是否值得实现。
- **有意不同**：不应为了“像微信”而机械复制，但要接受相应代价。

## 总对比矩阵

| 维度 | 历史 MVP（调研时） | 主流小程序共同做法 | 当时状态 | 当时判断 |
| --- | --- | --- | --- | --- |
| 构建产物与兼容性 | ZIP `.fma`，内含一个 `main.bytecode`、manifest、签名和 assets；包精确绑定 `runtimeId` | 配置、逻辑、视图和资源经平台工具构建为主包/分包；基础库版本和业务包分别演进 | 部分已有、模型不同 | **尽早定架构**：多 runtime 产物选择和 SDK 兼容策略；产物形式本身可有意不同 |
| 分包与下载 | 整个 `.fma` 一次下载到内存；运行时强制只有一个 `main` 模块 | 主包、普通/独立分包、预下载、缓存复用；部分平台还有异步组件/代码和增量更新 | 缺失 | **可后补**：先测真实包体；但多包 release snapshot 的协议需要尽早定 |
| 更新、缓存、回退 | 有原子落盘、离线回退、候选晋升、session 版本锁定；手动切版仅是 demo 夹具 | 冷启动同步/异步检查、后台下载、UpdateManager、灰度、最低版本、历史回滚、缓存淘汰 | 部分已有 | 生产由底层 `latest → pending → current` 更新状态机和 session 版本快照自动控制，不向用户暴露 active/inactive |
| 执行与渲染 | DDM Dart 代码在宿主 root/UI isolate 中直接生成 Widget | 通常为逻辑层 JS 与视图层 WebView/原生渲染器分离，经宿主 bridge 通信 | 有意不同 | **尽早确认信任模型**，不需要照搬双线程渲染 |
| 生命周期与页面栈 | Flutter Widget 生命周期；SDK 只有 `push/pop`；没有小程序 App/Page 生命周期或跨 App 组件出口 | 宿主定义 App/Page/Component 生命周期并维护受控页面栈 | 基本缺失 | 目标由 `MiniApp` 四方法提供页面、共享组件和生命周期；宿主管理页面与组件引用，需**尽早定架构** |
| 宿主能力与权限 | 页面上下文只有 navigator 和只读 assets；没有 Capability Broker | 网络、存储、登录、支付、媒体、位置等都经受控 API、权限和域名策略 | 缺失 | **尽早定架构**，具体 API 可分批后补 |
| 安全与供应链 | canonical manifest、archive/payload hash、ZIP 限制、`runtimeId` 校验；但使用客户端内置 HMAC 开发密钥 | 平台控制上传、审核、签名/校验、版本选择和能力授权 | 开发级部分已有 | 生产非对称信任根、元数据防重放和发布审计需**尽早定架构** |
| 资源与可变存储 | assets 随整包下载并全部解压到内存；只有同步 `bytes(path)`；没有私有数据存储 | 包内资源、远程资源、代码缓存与用户数据分离；存储按 app 隔离并受配额控制 | 部分已有 | 按 App/session、页面和共享组件引用管理归属；有效消费者结束后才逻辑卸载，图片、字体、懒加载可后补 |
| 进程与故障隔离 | 所有模块共享宿主 isolate、事件循环和 heap；已加载 library 无卸载 | 至少隔离逻辑/渲染上下文，能力经 bridge；具体是否 OS 进程隔离因平台而异 | 有意不同且缺少防护 | 第一方可接受；若允许不可信第三方，必须**重新定架构** |
| 开发工具与发布治理 | shell 构建、单测、Simulator smoke、本地 repository 和手动切版 | IDE 预览/调试/包分析、CI 上传、体验版、审核、灰度、RBAC、回滚和封禁 | 部分已有 | 可信构建/签名/发布审计需早定；完整 IDE 和后台**可后补** |
| 性能 | 已做宿主包体实验；整包下载、全量解压、单 UI isolate | 分包、预下载、流加载、代码注入优化、缓存/增量以及运行时预热 | 部分已有、模型不同 | 先补分阶段指标再决定分包，优化多数**可后补** |
| 可观测性 | 主要是 smoke marker 和错误字符串 | 启动、下载、注入、页面 ready、性能与线上错误均有工具/指标 | 缺失 | 事件 schema 应**尽早加入**，平台后台可后补 |
| 平台覆盖 | 当前真实验收只有 iOS Simulator 和一个固定工具链/runtime | 多宿主版本、多 OS、基础库兼容矩阵 | 缺失 | catalog 的多 runtime 模型需早定；Android/真机实现可逐步后补 |

## 1. 构建产物、分包与下载

### 当前已有

- `MiniAppPackageBuilder`（历史路径：`ddm_demo/packages/mini_app_protocol/lib/src/package.dart`）生成规范化 ZIP，包含 `manifest.json`、`manifest.sig`、bytecode 和 assets。
- `MiniAppPackageVerifier`（历史路径：`ddm_demo/packages/mini_app_protocol/lib/src/package.dart`）校验完整归档 hash、manifest、逐 payload hash、文件数量、单文件和总解压大小以及路径穿越。
- `MiniAppPackageManager`（历史路径：`ddm_demo/packages/mini_app_runtime/lib/src/package_manager.dart`）支持缓存命中、并发 single-flight、下载后校验和原子安装。
- 构建脚本把 Engine、Dart、platform dill、host dill、dynamic interface、编译器和配置共同计算为精确 `runtimeId`，见历史路径 `ddm_demo/tool/build_bytecode.sh`。这比只写一个业务 API 版本更严格。

### 与主流方案的差异

主流平台的构建工具会按配置输出主包和分包，并把逻辑层与视图层产物、静态资源放入相应下载单元。微信公开了主/分包、Zstandard、代码包复用、增量更新和 QUIC/HTTP2；支付宝明确主包和各分包分别构建；抖音、百度也按分包准备代码。[微信启动流程](https://developers.weixin.qq.com/miniprogram/dev/framework/performance/tips/start_process.html)、[支付宝分包](https://miniprogram.alipay.com/docs/miniprogram/mpdev/basic_capabilities_subpackage_loading)、[抖音启动流程](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/experience-optimization/launch/process)、[百度分包](https://smartprogram.baidu.com/docs/develop/framework/subpackages/)。快应用则公开 `.rpk/.rpks/.srpk` 和 release 签名产物。[快应用分包](https://doc.quickapp.cn/framework/subpackage.html)、[快应用打包](https://doc.quickapp.cn/ide/package.html)

当前 manifest 虽然是 `modules` map，但 `MiniAppManager._loadDefinition`（历史路径：`ddm_demo/packages/mini_app_runtime/lib/src/mini_app_manager.dart`）明确拒绝“不是恰好一个 `main` 模块”的包。因此现状是：

- 进入任何页面都下载整个版本；
- 代码和全部资源共用一个下载、校验、更新单位；
- 没有普通分包、独立分包、预下载、断点续传、流式校验、delta 或内容寻址去重；
- `HttpMiniAppArtifactTransport`（历史路径：`ddm_demo/packages/mini_app_runtime/lib/src/http_adapters.dart`）会把完整响应聚合为 `Uint8List`，Verifier 又把所有 ZIP entry 解压进内存。

此外，主流 JS/DSL 业务通常面向一个有版本协商能力的基础库；当前 bytecode 则精确绑定 `runtimeId`。这降低了误加载风险，却意味着每个在线宿主 runtime 都可能需要独立产物。当前 release JSON 只有一个 `active` 产物，尚不能表达同一业务版本针对多个 runtime 的产物矩阵。

### 判断

- **尽早定架构**：release 应表示“业务版本快照 → 目标 runtime → 一个或多个不可变 package”，以及 code/assets 是否可以独立成包。
- **可后补**：预下载、断点续传、delta、CDN 协议和独立分包。只有真实 bytecode/资源体积和 P95 首开时间证明有必要时再实现。
- **有意不同**：DDM 不需要生成另一份模板/样式视图 bundle；Flutter Widget bytecode 是其产物模型的一部分。

## 2. 更新、缓存和回退

### 当前已有

- release 与 package 使用 `runtimeId/appId/version/buildId/packageHash` 组合 key，见 `MiniAppRelease.cacheKey`（历史路径：`ddm_demo/packages/mini_app_runtime/lib/src/release.dart`）。
- package 文件和 active release 指针都采用临时文件 rename 的原子写入，见历史路径 `ddm_demo/packages/mini_app_runtime/lib/src/atomic_file_io.dart`、`ddm_demo/packages/mini_app_runtime/lib/src/package_store_io.dart` 和 `ddm_demo/packages/mini_app_runtime/lib/src/release_store_io.dart`。
- 远端网络失败或超时时可以使用上次成功 release；候选版本完成包校验、DDM load 和注册后才写 active release，见 `CachingMiniAppReleaseCatalog`（历史路径：`ddm_demo/packages/mini_app_runtime/lib/src/release_cache.dart`）与 `MiniAppManager.open`（历史路径：`ddm_demo/packages/mini_app_runtime/lib/src/mini_app_manager.dart`）。
- session 固定绑定 definition；v2 发布后已有 v1 session 仍使用 v1，新 session 可用 v2，手动回退后新 session 可复用 v1。Simulator smoke 已覆盖这些行为。

最后一项是测试能力，不是目标产品交互。生产设计不应让最终用户选择 active/inactive。对小程序开发者应暴露主流 UpdateManager 语义：检查到更新、更新包下载完成、下载失败和请求重启应用；宿主内部则维护 `latestRelease`、`pendingRelease`、`currentRelease` 和每个会话不可变的 `sessionRelease`。其中 current 是本机默认启动且最后已知健康的版本；历史 fallback 和坏版本 quarantine 只是底层容灾细节，不进入公共 API。

### 仍有差距

主流平台把“发现更新、下载完成、切换运行版本”分开，通常在冷启动检查，异步下载后下次冷启动应用，也可通过 UpdateManager 请求重启。[微信更新机制](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/update-mechanism.html)、[支付宝 UpdateManager](https://miniprogram.alipay.com/docs/miniprogram/mpdev/api_update_updatemanager_overview)、[抖音运行时](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/runtime)、[百度 UpdateManager](https://smartprogram.baidu.com/docs/develop/api/open/UpdateManager-applyUpdate/)

当前实现还有这些重要空白：

- 每次 `open` 都查询远端 active release，没有冷启动快照、后台更新和用户确认应用的状态机；同一宿主进程可以同时加载同一 app 的多个版本。
- active release 在注册成功后、页面 factory 和首帧成功前就已晋升；页面构造或首帧崩溃不能触发自动回退。
- 只有元数据请求的网络/超时错误会离线 fallback；远端坏包、签名失败、DDM load 失败或缓存包损坏时不会自动尝试上一稳定版本。
- 缓存文件存在但损坏时直接失败，不会删除后重新下载；也没有总配额、LRU、当前/上一稳定版本保留规则、低磁盘处理和跨版本内容去重。
- DDM library 无卸载，反复加载新版本会持续增加进程内代码和 static 状态；当前没有版本数或内存阈值。
- 回退只是开发 server 切 active 指针，没有灰度 cohort、最低可用版本、kill switch、崩溃率门禁和客户端收敛策略。

### 判断

会话锁版、不可变 cache key 和原子安装方向正确。下一步应由底层实现：后台检查得到 latest，下载和校验成功后形成 pending；下一次冷启动或 `applyUpdate()` 重启时尝试 pending，对可捕获且确认属于包/运行故障的入口、App 创建或首次 UI 健康失败隔离版本并自动尝试 current；通过健康门槛后再把 pending 原子晋升为 current。未知路由、组件或非法 args 是请求错误，不因此隔离包；VM / 进程崩溃不保证同调用恢复。仅组件运行的健康门槛与更新策略还需细化。灰度后台和 UpdateManager UI 可后补。

## 3. 执行与渲染模型

微信、抖音、百度公开的是逻辑层 JS 与视图层 WebView/平台渲染器分离，通信由客户端中转；这让宿主能够控制 DOM、网络、组件和设备能力。[微信运行环境](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/env.html)、[抖音运行时](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/runtime)、[百度运行环境](https://smartprogram.baidu.com/docs/develop/framework/operating-environment/)

当前 DDM MVP 则是：

```text
一个 FlutterEngine / root isolate / UI event loop / heap
  ├── 宿主 AOT
  ├── mini_app_sdk
  ├── DDM app v1 libraries
  ├── DDM app v2 libraries
  └── 同一棵 Flutter Widget tree
```

动态模块直接返回 `StatefulWidget`，页面实现见历史路径 `ddm_demo/packages/feature_mini_app_hello_shared/lib/hello_mini_app.dart`，宿主直接将其插入 `Navigator`，见历史路径 `ddm_demo/app/lib/mini_app_mvp_app.dart`。它没有 `setData`、序列化和逻辑/视图 bridge 成本，但也带来三项根本差异：

- 任意同步重计算会直接阻塞宿主 UI；
- dynamic interface 中公开的 Flutter 类型和成员成为长期 ABI，并影响宿主 tree shaking；
- mini app 的主题、布局、语义、异常和全局/static 状态都与宿主运行时耦合。

这是**有意不同**，不应复制微信的 WebView 架构。但必须现在决定产品只接入可信第一方模块，还是以后允许不可信第三方。后者无法仅靠缩窄 `dynamic_interface_mini_app.yaml`（历史路径：`ddm_demo/dynamic_interface_mini_app.yaml`）实现；如果逻辑迁移到 isolate/进程，live Widget 也无法跨隔离边界，SDK 和 UI 模型都要重做。

## 4. 生命周期与页面栈

主流小程序由宿主产生稳定的 App/Page 生命周期，路由 API 操作框架维护的页面栈；例如 `navigateTo/redirectTo/navigateBack/switchTab/reLaunch` 具有不同销毁、隐藏和复用语义。[微信页面路由](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/route.html)、[支付宝页面栈](https://miniprogram.alipay.com/docs/miniprogram/mpdev/framework_page_getcurrentpages)、[抖音页面路由](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/miniapp-framework/logic-layer/page-path)

当前 `mini_app_sdk.dart`（历史路径：`ddm_demo/packages/mini_app_sdk/lib/mini_app_sdk.dart`）只有：

- `MiniAppNavigator.push/pop`；
- `MiniAppSession.close()` 的布尔关闭标记；
- Flutter Widget 自己的 `initState/build/dispose`。

尚无 app launch/show/hide、page load/show/ready/hide/unload、宿主前后台、内存告警、session callback 清理，也没有 replace、reLaunch、Tab、栈深限制、并发导航排队、启动场景、referrer 或页面栈查询。Widget 生命周期不能作为跨 Flutter 版本稳定的小程序生命周期契约；例如 `build` 可多次调用，也不等于 page ready。

这是**尽早定架构**项：先定义小而稳定、由宿主发出的生命周期事件和页面栈状态机，具体 TabBar/UI 可以后补。

2026-09-08 的目标协议已简化：移除公共 `MiniAppDefinition` 和 Config 包装层，DDM 入口返回可复用的 `MiniAppFactory` 函数，每个新 session 通过它创建 `MiniApp`。App 保留四个方法：带 `args` 的 `pageFactory`、`componentFactory`，以及 `onLifecycle`、`close`。宿主 `MiniAppSession` 管理版本、页面、组件引用和资源；恢复及内部导航复用原 App。具体接口见[框架设计第 7 节](flutter-ddm-mini-app-framework-design.md#7-简化的-app-与共享组件协议)。无 route 列表时改为按请求校验，默认入口和启动前能力预检不再隐含存在。当时组件实例复用策略尚待确认，也尚未迁移当时的 MVP；现行接口与运行行为以 [SDK README](../../pkgs/mini_app_sdk/README.md) 为准。

## 5. 宿主能力、权限与隐私

主流平台并不把原生对象直接交给业务代码。网络、文件、存储、登录、支付、位置、相机等都通过 JSAPI/系统接口进入宿主，宿主可实施域名、权限、隐私和版本检查。抖音官方运行时明确说逻辑层网络请求和双线程通信由客户端中转，并在安全指南中要求最小权限与敏感逻辑服务端化。[抖音启动流程](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/experience-optimization/launch/process)、[抖音安全开发指南](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/security-requirements/security-development-guide)

当前 `MiniPageContext` 只提供 navigator 与 package assets，没有：

- HTTP/domain allowlist；
- 私有存储、文件和配额；
- 登录、用户身份、支付；
- 剪贴板、相机、相册、位置、媒体等权限；
- analytics、crash attribution、宿主页面/其他小程序跳转；
- capability 声明、用户授权和运行时 feature negotiation。

精确 Material facade 与 dynamic interface 是**编译期可见性/ABI 控制**，不是每个 app、每个用户、每次调用的运行时授权。

Capability Broker、作用域化 context、权限声明和 API 版本协商必须**尽早定架构**；具体业务 API 可以按需求逐个增加。否则模块一多，直接暴露的插件和宿主对象会成为无法收回的兼容与安全债务。

## 6. 安全信任与发布者治理

当前包验证做得比一般 POC 完整：canonical JSON、完整包 SHA-256、逐文件 SHA-256、manifest signature、runtime 绑定、禁止未声明 entry、路径穿越和 ZIP 解压上限都已经实现，见历史路径 `ddm_demo/packages/mini_app_protocol/lib/src/package.dart`。

但它仍明确是开发安全模型：

- `DevHmacManifestSigner`（历史路径：`ddm_demo/packages/mini_app_protocol/lib/src/signature.dart`）同时签名和验签；对称密钥通过历史路径 `ddm_demo/tool/mini_app_mvp_config.sh` 编入宿主配置。客户端能验签就拥有伪造能力。
- transport 接受 HTTP 或 HTTPS；release metadata 本身没有签名、keyId、时间戳、有效期、channel/cohort 绑定或防降级信息。
- 没有生产公钥轮换、撤销、紧急封禁、发布者身份和审计日志。
- 包真实性不等于执行安全：DDM 模块与宿主共享进程，当前也没有 Capability Broker。
- 本地 server 的发布/回退 endpoint 是 loopback 开发工具，不是带 RBAC、审批和审核的发布控制面。

主流平台把上传、审核、版本选择和包下载放在平台控制面；支付宝明确说明构建包增加签名，微信和抖音明确说明客户端下载后校验包。[支付宝 How it works](https://miniprogram.alipay.com/home)、[微信启动流程](https://developers.weixin.qq.com/miniprogram/dev/framework/performance/tips/start_process.html)、[抖音启动流程](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/experience-optimization/launch/process)

生产非对称签名、可信 builder、签名 release snapshot、防重放/降级和审计是**尽早定架构**项；内容审核后台本身可以在第一方 MVP 后补。

## 7. 资源与存储

当前资源链已经具备“随版本签名、hash 校验、按相对路径读取和旧 session 版本隔离”的基本性质。不过 `VerifiedMiniAppPackage`（历史路径：`ddm_demo/packages/mini_app_protocol/lib/src/package.dart`）会把所有模块与 assets 解压并保存在内存 map 中，`assetBytes` 每次还会复制一份；`_LoadedMiniAppDefinition` 长期持有 package assets。它适合一个文本资源的 demo，不适合大量图片、字体或视频。

还缺少：

- 代码包、资源包和远程资源的分层；
- 文件/流读取、图片解码缓存、字体、locale、density/theme variant；
- 静态资源 CDN 域名和缓存策略；
- 按 appId/userId 隔离的可变 KV/文件存储、配额、迁移和清理；
- “清代码缓存”和“清用户数据”两套独立语义。

应**尽早**定义资源 URI、app/user namespace、配额和版本边界；具体图片组件、字体和资源分包可以后补。不要把用户可变数据写进 `.fma` cache，也不要长期把所有 assets 作为 byte array 固定在 loaded definition 中。

`MiniApp.close()` 可以成为业务清理的明确 seam：宿主确认 session 的页面、共享组件和准备操作均已释放后，发送相应生命周期、至多调用一次 App 的 `close()`，并丢弃 App、Widget、运行上下文、capability 和该运行拥有的资源引用。没有其他消费者的资源缓存才具备回收条件，磁盘仍可保留已验证包。隐藏或 `reLaunch` 替换页面期间短暂的空栈不结束 App；没有自己的页面但组件仍嵌在其他 App 中时，同样不能释放其所需 scope/bytes。用户关闭界面后是否后台保活仍需单独定义。

这里必须区分**逻辑卸载**和 **VM library 卸载**：宿主可以丢弃前述对象和 bytes 的引用，但当前 DDM 不能把已经载入的 Dart library、类型元数据或 static 字段从 VM 移除，也不能强制清除业务保留的引用。进程内仍要保留最小的 App 创建函数和产物身份记录以支持再次创建 App，不能保留已结束的 App、scope 或捕获它们的 UI builder；真正释放已加载代码只能依赖进程退出。

## 8. 进程与故障隔离

当前只有 package/load 阶段的错误边界。DDM load 异常会区分“尚未进入 VM”和“可能已进入 VM”，但页面运行后的同步死循环、内存暴涨、未捕获异常、插件崩溃都可能影响整个宿主；退出 session 也不能卸载 library 或清除模块 static 字段。

主流平台公开的“双线程/逻辑视图分离”不等于每个小程序一定拥有独立 OS 进程，不能夸大其隔离级别；但业务逻辑至少处于受控 JS 环境，系统能力通过 bridge，宿主可以管理其执行上下文。当前 DDM 的 live Widget 方案没有这个边界。

因此：

- **可信第一方**：保留单 isolate 是合理的有意简化，但需增加运行时错误归因、内存/版本阈值、页面 error boundary 和必要的 watchdog。
- **不可信第三方**：这不是“补几个权限 API”能解决的问题，必须改为 isolate/进程 + 消息协议，或声明式 UI renderer；属于产品级架构分叉。

## 9. 开发工具与发布治理

当前仓库已有可重复构建、静态分析、protocol/runtime 单测、真实 DDM Simulator smoke、线上/离线、v1/v2/回退验收，而且会检查 bytecode 和 `.fma` 没有误打入 Runner.app。这是很好的工程基础。

与主流平台相比，仍缺少 IDE 预览、调试器、页面/网络/存储 inspector、包依赖和体积分析、source map/符号上传、API compatibility lint、体验版、上传凭证、审核、灰度、RBAC、隐私声明和发布审计。微信公开提供“预览 → 上传 → 审核 → 发布”和 `miniprogram-ci`；支付宝也把每次 DSL 版本作为代码包上传发布。[微信发布流程](https://developers.weixin.qq.com/miniprogram/dev/framework/quickstart/release.html)、[微信 miniprogram-ci](https://developers.weixin.qq.com/miniprogram/dev/devtools/ci.html)、[支付宝创建版本](https://miniprogram.alipay.com/docs/miniprogram/mp_lifecycle/upload)

应先做可信 CI builder、不可变 artifact、生产签名、兼容矩阵和审批记录；完整 IDE、管理后台 UI 和第三方生态均可后补。

## 10. 性能与可观测性

仓库已经做过包体实验：精确窄接口相对静态基线，测试中的 Runner.app 增加 2.54 MiB（18.2%），压缩 IPA 增加 0.93 MiB（15.5%）；宽 Material 接口会显著放大 AOT 和资源保留。该实验不是当前 hello MVP 的生产包体，但证明 dynamic interface 宽度必须治理，见 [历史包体测量报告](ddm-release-size-comparison.md)。

DDM 直接 Widget 渲染省去了主流小程序的逻辑/视图序列化与 bridge 成本；相反，它把下载、解压、DDM load、业务执行和帧调度都压在同一宿主进程，且无法卸载旧版本。当前没有首开/二开、峰值内存、DDM load、首帧、连续版本加载和主线程卡顿的基准。

可观测性目前只有 `debugPrint`、smoke marker 和直接透出的异常字符串；没有统一阶段事件。至少应尽早固定：

```text
release.resolve
package.cache_hit
download.start/end
verify.start/end
install.end
ddm.load.start/end
module.register.end
page.create
page.first_frame / ready
session.close
```

共同维度应包含 `appId/version/buildId/runtimeId/packageHash/path/cacheHit/sessionId`，线上再聚合 P50/P95/P99、失败率、崩溃率和自动回退率。微信/抖音把 meta、包下载、校验、代码注入和首屏渲染区分为独立启动阶段，这也是自研监控应采用的边界。[微信启动流程](https://developers.weixin.qq.com/miniprogram/dev/framework/performance/tips/start_process.html)、[抖音启动流程](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/experience-optimization/launch/process)

先有分阶段数据，再决定是否投入分包、预下载、增量和流加载；否则无法判断复杂度换来了什么。

## 当时的推荐优先级（历史讨论）

以下保留调研时的建议，不表示这些条目都是本期迁移的前置条件。现行范围与确认状态以 [SDK README](../../pkgs/mini_app_sdk/README.md) 和 [构建工具文档](../../pkgs/mini_app_tool/README.md) 为准。

### P0：继续扩展 MVP 前确定

1. 产品信任边界：只运行第一方代码，还是允许第三方；当前方案应明确选择第一方。
2. 统一应用协议：DDM 入口返回 App 创建函数；`MiniApp` 四方法提供带参数的页面/共享组件、业务状态与生命周期，宿主 session 管理挂载及资源释放。
3. 稳定 SDK：页面栈语义、Capability Broker、权限和 feature negotiation。
4. 底层版本状态机：`latest/pending/current/session` 四个状态，健康晋升和坏版本自动回退；对开发者暴露 UpdateManager 事件，不向最终用户暴露 active/inactive。
5. 生产信任链：非对称签名、可信构建、signed release snapshot、key rotation/revocation 和防降级。
6. 多 runtime release 模型：同一业务版本如何为 iOS/Android及不同宿主工具链选择兼容产物。
7. 存储边界：代码缓存、资源缓存和用户数据的 namespace、配额及逻辑卸载语义。
8. 基础可观测事件：在状态机变复杂前固定阶段和错误码。

### P1：有真实体积和延迟数据后实现

1. 普通/独立分包、资源分包和预下载。
2. 缓存 LRU、内容去重、断点续传、流式校验与增量更新。
3. 完整 TabBar、跨小程序跳转和更丰富的系统能力。
4. 性能面板、灰度后台、UpdateManager UI 和运营告警。

### 不建议为了对齐主流而复制

1. 不必把 Flutter Widget 再拆成 JS 逻辑层 + WebView 视图层，除非信任模型要求强隔离。
2. 不必复刻任何厂商私有包格式；`.fma` 只要是版本化、可验证和可演进的公开协议即可。
3. 不必一开始实现所有 JSAPI 和开发者平台；先稳定能力 broker 和 SDK seam，再按第一方业务需求增加。

## 资料边界

- 历史实现事实来自原 `ddm_demo/` 目录下的源码、测试和构建脚本；现行目录与操作入口见 [根 README](../../README.md)。
- 主流动态下发、执行、分包、更新与安全事实汇总见 [`mini-app-runtime-official-sources.md`](./mini-app-runtime-official-sources.md)。
- 路由定义方式单独见 [`mainstream-mini-app-routing.md`](./mainstream-mini-app-routing.md)，本文不重复比较 route 真相源。
- Flutter DDM 框架的设计演进见 [框架设计](./flutter-ddm-mini-app-framework-design.md)；本文标为“缺失”的能力仅反映历史快照，不据此判断现行实现。
