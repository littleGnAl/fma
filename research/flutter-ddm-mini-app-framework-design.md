# 基于 Flutter DDM 的小程序框架实现方案

> 目标：在本项目已经验证的 Flutter Dart Dynamic Modules（DDM）能力上，设计一个可以动态下载、安装、加载、路由和更新的第一方小程序框架。
>
> 本文不再重复调研 DDM 本身。DDM 能力边界以本仓库的 [DDM demo](../ddm_demo/README.md)、[DDM 产物调研](../flutter_ddm_artifacts.md)、[Release 包体实验](../ddm_demo/release_size_comparison.md)和[小程序运行时调研](mini-app-runtime-research.md)为前提。

## 1. 结论

DDM 只能解决最后一步：**把一组新的 Dart library 加入正在运行的 Flutter App，并执行入口函数**。它不提供小程序包协议、下载、缓存、签名、路由、生命周期、版本选择或回退。

因此完整框架应分为三部分：

1. **宿主运行时**：路由、包管理、DDM 加载、模块注册、生命周期和宿主能力。
2. **构建与包协议**：把小程序源码编译成 bytecode，连同 manifest 和资源形成可验证的包。
3. **分发控制面**：提供版本元数据和包文件；客户端依据自己的 `runtimeId` 获取兼容产物。

第一版建议采用以下约束：

- 只加载团队内部构建和签名的第一方代码。
- 一个小程序版本编译成一个主 bytecode；它一次性注册该版本的全部页面。
- 小程序的图片、JSON 等资源放在 bytecode 外层的小程序包中。
- 小程序只依赖固定的宿主 SDK；不直接依赖另一个动态小程序模块。
- 小程序会话启动时锁定版本；会话存活期间不混入新版本。
- 每个版本使用唯一的 Dart library URI 前缀；新版本通过“加载新代码 + 切换活动注册表”实现，不尝试覆盖旧 library。

这已经足以实现：首次路由按需下载、二次打开走缓存、多个页面跳转、宿主能力调用、后台预下载、版本更新和回退。

## 2. 设计假设

当前方案建立在项目已经验证或确认的事实之上：

- Flutter 宿主可以通过 `loadModuleFromBytes` 加载 DDM bytecode。
- 动态模块可以返回对象或闭包、调用宿主接口、创建 Flutter Widget，并维护 `StatefulWidget` 状态。
- 宿主和模块必须使用匹配的 Flutter、Dart、platform dill、编译配置和 dynamic interface。
- dynamic interface 越宽，宿主 AOT tree shaking 损失越大；直接暴露完整 Material 接口代价明显。
- 当前 DDM 没有稳定的跨版本 bytecode ABI，没有完整 provenance 校验，也没有模块卸载接口。
- DDM 与宿主共享进程和堆，不是第三方代码沙箱。

所以本文设计的是**第一方动态业务模块框架**。如果目标变为允许运行不可信第三方小程序，必须增加真正的隔离运行时；仅靠 DDM 和 dynamic interface 不够。

## 3. 小程序概念如何映射到 DDM

| 小程序概念 | Flutter DDM 实现 |
| --- | --- |
| 小程序宿主/基础库 | DDM-enabled Flutter Engine + 宿主 AOT + `mini_app_sdk` |
| `app.json` | 签名包中的 `manifest.json` |
| 小程序代码包 | bytecode、manifest、assets 组成的外层包 |
| 页面代码 | bytecode 中注册的 `MiniPageFactory` |
| JSAPI | 宿主提供的 scoped capability interfaces |
| 页面路由表 | manifest 静态声明 + bytecode 加载后的事务性注册表 |
| 分包下载 | Router 请求目标页时调用 Package Manager 准备对应模块 |
| 生命周期 | 宿主路由和 AppLifecycleState 转换成小程序事件 |
| 版本更新 | 元数据选版、后台安装、下次会话切换活动版本 |
| 回退 | 将新会话的活动版本指针切回已验证旧包 |

Flutter 方案不需要复制微信的“JS 逻辑层 + WebView 渲染层”。动态页面本身就是 Flutter Widget，直接加入宿主 Widget tree；需要借鉴的是包、路由、版本和能力治理，而不是渲染架构。

## 4. 总体架构

```text
构建侧
  Host Build Kit ──> MiniApp Compiler ──> signed .fmp package
                                              │
                                      Artifact Repository/CDN
                                              │
                                      Release Metadata

设备侧
  Host Router
      │ resolve(miniapp://appId/path)
      ▼
  MiniApp Manager
      ├── Release Resolver
      ├── Package Manager: download / verify / install / cache
      ├── DDM Runtime Adapter: loadModuleFromBytes
      ├── Transactional Module Registry
      ├── Session & Lifecycle Manager
      └── Capability Broker
                  │
                  ▼
       DDM-enabled Flutter Engine
```

### 4.1 对宿主暴露一个深模块

宿主业务不应该分别调用下载器、校验器、DDM loader 和注册表。外部 seam 只需要一个较小的 interface：

```dart
abstract interface class MiniAppManager {
  Future<ResolvedMiniPage> resolve(MiniAppLocation location);

  Future<void> prefetch(MiniAppId appId);
}
```

`resolve` 在内部完成选版、下载、校验、安装、加载、注册和页面解析。宿主 Router 只处理三类结果：加载中、可展示页面、可展示错误。

`prefetch` 只负责选版、下载、校验和安装，不调用 DDM loader。这样预下载不会把暂时不用的 Dart library 永久加入当前进程；真正发生路由跳转时，再由 `resolve` 完成进程内加载和注册。

复杂的 Release Resolver、Package Manager 和 DDM Runtime Adapter 都是 `MiniAppManager` 的内部 seams，不应泄漏到普通页面调用方。

### 4.2 建议的代码布局

```text
packages/
  mini_app_sdk/        # 宿主与动态模块共同编译的稳定 interface
  mini_app_runtime/    # MiniAppManager 的宿主实现
  mini_app_protocol/   # manifest、版本和错误模型
tool/
  mini_app_builder/    # bytecode 编译、组包、签名
examples/
  mini_app_host/
  mini_apps/hello/
```

其中 `mini_app_sdk` 必须保持小而稳定；`mini_app_runtime` 应隐藏绝大多数状态机和 I/O 细节。

### 4.3 运行时拓扑：一个 Engine、一个 UI isolate

第一版不为每个小程序创建独立 FlutterEngine 或 isolate：

```text
FlutterEngine
└── Root isolate
    ├── 宿主 AOT library
    ├── mini_app_sdk
    ├── 小程序 A v1 DDM libraries
    ├── 小程序 B v3 DDM libraries
    └── 同一棵 Flutter Widget tree
```

这使动态 Widget 可以直接进入宿主 Widget tree，也是当前 demo 已验证的路径。但它同时意味着：

- 所有小程序共享 UI isolate、事件循环和 heap；同步死循环或重计算会阻塞宿主 UI。
- 同一 `appId/version` 的多次 session 复用同一组已加载 library。
- Dart library 顶层变量和 static 字段可能跨 session 保留到进程结束。
- `MiniAppSession` 只是框架的逻辑隔离，不是 VM 或内存隔离。

因此 session 级状态应放在宿主创建的 `MiniPageContext` 或模块显式创建的 session object 中，不应依赖“退出小程序后 static 一定清空”。若未来要隔离不可信逻辑，需要另做 isolate + 消息协议或声明式 UI renderer；该模式不能直接复用返回 live Widget 的 interface。

## 5. 小程序包格式

建议定义独立扩展名，例如 `.fmp`（Flutter Mini Program），第一版可使用 ZIP 容器：

```text
hello-1.2.0.fmp
├── manifest.json
├── manifest.sig
├── modules/
│   └── main.bytecode
└── assets/
    ├── images/logo.webp
    └── data/cities.json
```

bytecode 不是完整的小程序包。外层容器负责资源、元数据和供应链校验。

### 5.1 Manifest 示例

```json
{
  "schemaVersion": 1,
  "appId": "com.example.weather",
  "version": "1.2.0",
  "buildId": "20260826.3",
  "runtimeId": "sha256:...",
  "hostApiVersion": 1,
  "entryRoute": "/pages/home",
  "modules": {
    "main": {
      "file": "modules/main.bytecode",
      "sha256": "...",
      "size": 48321,
      "libraryPrefix": "miniapp/com.example.weather/1.2.0/20260826.3"
    }
  },
  "routes": {
    "/pages/home": "main",
    "/pages/detail": "main"
  },
  "assets": {
    "images/logo.webp": {"sha256": "...", "size": 12084},
    "data/cities.json": {"sha256": "...", "size": 9801}
  },
  "capabilities": ["network.weather", "storage.private"],
  "network": {
    "allowedHosts": ["api.example.com"]
  }
}
```

设计要求：

- Release Metadata 负责声明 `.fmp` 文件 URL、总大小和归档 hash。
- `manifest.sig` 对规范化后的 `manifest.json` 签名。
- manifest 中每个 payload 都带 hash 和大小，安装时逐项验证。
- `appId`、版本、路由和权限以签名 manifest 为准，不能信任 bytecode 自报的数据。
- 缓存 key 至少包含 `appId + version + runtimeId + packageHash`。

## 6. 构建流程

### 6.1 宿主发布时生成 Host Build Kit

每个宿主版本除了 App 产物，还要保存一份供后续小程序编译使用的 Build Kit：

```text
host-build-kit/<runtimeId>/
├── host_no_aot.dill
├── dynamic_interface.yaml
├── platform_strong.dill
├── package_config.json
├── build_defines.json
└── toolchain.json
```

`runtimeId` 不能只使用业务接口版本。建议由以下输入的 hash 生成：

- Flutter/Engine revision；
- Dart SDK revision；
- platform dill hash；
- `host_no_aot.dill` hash；
- dynamic interface hash；
- target model、build mode 和 Dart defines。

`hostApiVersion` 表示业务语义兼容性，`runtimeId` 表示 bytecode 是否能够被这个具体宿主安全加载，两者不能互相替代。

### 6.2 小程序编译

Builder 根据目标 `runtimeId` 取得对应 Build Kit，再调用项目已经验证的 Flutter DDM 编译链：

```text
dart2bytecode
  --target flutter
  --platform <platform_strong.dill>
  --import-dill <host_no_aot.dill>
  --validate <dynamic_interface.yaml>
  --prefix-library-uris <unique app/version/build prefix>
  <module entrypoint.dart>
```

之后执行：

1. 收集 bytecode 与静态资源；
2. 生成 manifest 和逐文件 hash；
3. 使用发布密钥签名 manifest；
4. 生成 `.fmp`；
5. 上传产物并发布 `runtimeId → artifact` 映射。

同一个业务版本可以拥有多个 `runtimeId` 产物，以兼容仍在线的不同宿主版本。是否能够在 iOS 和 Android 之间复用同一 bytecode，应由构建结果和真机测试确认；第一版按 `runtimeId` 独立构建，内容相同再由存储层按 hash 去重。

## 7. 动态模块入口与注册协议

DDM 入口无参数并返回 `Object?`。建议沿用本项目已经验证的“返回初始化闭包”模式，不让入口直接返回任意路由 Map：

```dart
typedef MiniAppInitializer = void Function(MiniAppRegistrar registrar);
typedef MiniPageFactory = Widget Function(MiniPageContext context);

abstract interface class MiniAppRegistrar {
  void registerPage(String path, MiniPageFactory factory);
  void registerLifecycle(MiniAppLifecycleCallback callback);
}

typedef MiniAppLifecycleCallback = void Function(MiniAppLifecycleEvent event);
```

动态模块：

```dart
@pragma('dyn-module:entry-point')
Object? dynamicModuleEntrypoint() {
  return (MiniAppRegistrar registrar) {
    registrar.registerPage('/pages/home', buildHomePage);
    registrar.registerPage('/pages/detail', buildDetailPage);
    registrar.registerLifecycle(onLifecycleEvent);
  };
}
```

宿主加载时：

```dart
final result = await ddmRuntime.load(bytes);
if (result is! MiniAppInitializer) {
  throw const InvalidMiniAppEntrypoint();
}

final transaction = registry.begin(manifest);
result(transaction.registrar);
transaction.validateAndCommit();
```

注册必须是事务性的：

- Registrar 被绑定到 manifest 中的 `appId/version`，模块不能注册到其他小程序。
- 先写入 staging registry；所有注册成功后再一次性 commit。
- 注册路由必须与 manifest 声明相符。
- 重复路径、非法路径、入口类型错误或初始化异常都不污染活动路由表。
- 即使注册失败，DDM library 可能已经加入当前进程，因此该模块应标记为本次进程不可重试，而不是重复执行 loader。

## 8. Mini App SDK 与宿主能力

### 8.1 不直接暴露完整 Flutter Material

本仓库的包体实验已经表明，宽泛暴露完整 Material 会显著扩大宿主 AOT。建议提供一个受控 facade：

```dart
// mini_app_ui.dart
export 'package:flutter/material.dart'
    show
        BuildContext,
        Widget,
        StatelessWidget,
        StatefulWidget,
        State,
        Text,
        Column,
        Row,
        ...;
```

再由生成工具根据批准的组件集合维护 dynamic interface。对长期稳定的小程序 SDK，按“允许的类型集合”管理通常比在 YAML 中手写每个成员更易维护，包体也接近精确成员白名单。

### 8.2 所有设备能力经过 Capability Broker

模块不应直接获得 `dart:io`、MethodChannel、插件实例或任意文件路径。`MiniPageContext` 只暴露作用域化能力：

```dart
abstract interface class MiniPageContext {
  MiniAppNavigator get navigator;
  MiniAppHttp get http;
  MiniAppStorage get storage;
  MiniAppAssets get assets;
  MiniAppAnalytics get analytics;
}
```

这些对象由宿主创建并绑定当前 `appId`：

- `http` 自动检查 manifest 中的域名和 capability；
- `storage` 自动加小程序命名空间和配额；
- `assets` 只能访问当前已安装包中的文件；
- `navigator` 只接受框架路由，不把宿主 Navigator 任意暴露出去；
- 原生插件全部静态集成在宿主，通过窄 interface 转发。

dynamic interface 是编译期可见性控制，不是真正沙箱。即使类型列表很窄，也不能把拥有无限权限的宿主对象间接交给模块。

## 9. 路由与按需下载

统一使用如下目标表示：

```text
miniapp://<appId>/<path>?<query>
```

例如：

```text
miniapp://com.example.weather/pages/detail?city=shanghai
```

### 9.1 首次跳转时序

```text
用户点击
  → Host Router push MiniAppGatePage
  → Release Resolver 选择 appId 对应版本和 runtimeId 产物
  → Package Manager 检查本地安装
  → 下载到临时文件
  → 校验归档 hash、manifest 签名和逐文件 hash
  → 原子安装并写入 installed index
  → 读取 main.bytecode
  → DDM Runtime Adapter.load(bytes)
  → 入口函数向 staging registry 注册页面
  → 校验 manifest 与注册结果
  → 创建版本锁定的 MiniAppSession
  → GatePage 展示目标 Widget
```

路由先进入 `MiniAppGatePage`，这样加载过程中返回键、错误页和重试都有明确归属；DDM 加载完成前不能直接调用目标 page factory。

### 9.2 已缓存和已加载

- **已安装但未加载**：跳过网络与安装，仍要读取 bytecode 并执行注册。
- **当前进程已加载**：直接复用对应的 `LoadedMiniAppDefinition`，绝不能再次加载同一 bytecode。
- **相同包并发请求**：共享一个 single-flight Future，避免重复下载和重复注册。
- **用户退出加载页**：取消当前导航等待；共享下载可根据策略继续成为预取任务。
- **后台预取**：只推进到 `installed`，不推进到 `registered`；否则无法卸载的 DDM library 会无谓占用当前进程内存。

### 9.3 路由所有权

页面栈永远由宿主 Router 管理。动态模块只能通过 `MiniAppNavigator` 请求：

- 小程序内部 `push/replace/back`；
- 跨小程序跳转；
- 返回宿主页面。

宿主负责把每次目标路由解析为具体的 `appId/version/module/path`，因此模块下载和页面栈不会形成两套不一致状态。

## 10. 安装状态与加载状态必须分开

```text
包状态：
absent → resolving → downloading → verifying → installing → installed

进程状态：
notLoaded → loading → registered → active
                       └→ rejected
```

磁盘缓存可以删除，但当前进程已经加载的 Dart library 不能因此消失。反过来，磁盘上已经安装的包也不代表当前进程已经有可调用的 page factory。

建议分别维护：

```text
InstalledPackageIndex   # 磁盘事实
LoadedModuleTable       # 当前进程事实
ActiveSessionTable      # 当前页面栈正在使用的版本
```

`LoadedModuleTable` 和加载 single-flight 至少应以 `runtimeId + appId + version + buildId + packageHash` 为 key。只用业务版本号不足以区分重新构建的产物，也无法防止把不同宿主运行时的 definition 错误复用。

将三者混成一个 `isLoaded` 布尔值会导致更新、回退和并发导航出现错误。

## 11. 版本更新与回退

DDM 的新增语义非常适合“加载不同小程序版本”，但不适合原地覆盖已有 Dart library。解决方式如下。

### 11.1 每个版本使用唯一 library URI

```text
miniapp/<appId>/<runtimeId>/<version>/<buildId>/...
```

同一 bytecode 在一个进程中只加载一次。新版本使用新前缀，所以它添加的是一组新的 library；活动注册表再指向新版本的 page factories。

### 11.2 会话版本快照

一个 `MiniAppSession` 从打开第一个页面到该小程序页面栈完全退出，始终绑定同一个版本：

- 后台发现新版本时，只下载和安装，不改变现有 session。
- 下一次新 session 才选择新版本。
- 已经打开的页面和页面间跳转继续使用旧版本注册表。
- 这样不会出现旧页面调用新代码、旧状态传给新类型的混合运行。

### 11.3 回退

回退只改变**新 session 的选版指针**：

1. 选择本地保留的上一稳定版本；
2. 若该版本已在当前进程注册，复用其 definition；
3. 否则加载旧包并注册；
4. 当前已经打开的 session 仍保持原版本，除非产品明确要求关闭它。

由于当前没有 unload，频繁在一个进程内加载很多版本会积累代码和元数据。第一版应限制每个 `appId` 每个进程加载的版本数；超过阈值时把新版本留到下次冷启动启用。

## 12. 生命周期

宿主用页面包装器把 Flutter/Router 事件转换成稳定的小程序事件：

| 小程序事件 | 触发点 |
| --- | --- |
| `appLaunch` | MiniAppSession 创建且注册完成，只触发一次 |
| `appShow` | 小程序首个页面可见，或 App 回到前台 |
| `appHide` | 小程序没有可见页面，或 App 进入后台 |
| `pageLoad` | 路由参数解析完成、首次构建前 |
| `pageShow` | Route 成为顶部可见页 |
| `pageReady` | 首帧结束后的 post-frame callback |
| `pageHide` | 被其他 Route 覆盖或 App 后台 |
| `pageUnload` | Route dispose |

生命周期由宿主发出，不能让每个动态页面自行推断 Navigator 和 App 状态。事件应包含 `appId/version/path/sessionId`，并保证单个页面内有序。

关闭 session 时，宿主必须释放 Registrar 中登记的 session callbacks、页面引用和 capability objects。它可以回收业务对象，却不能卸载已经加入 VM 的 library；动态模块自己保存在 static 字段里的引用也无法由宿主强制清理。

## 13. 动态资源

下载后的资源不属于 Flutter 编译期 `rootBundle`。模块不应直接使用普通 `AssetImage` 假设文件已经进入 App bundle，而应通过宿主资源 interface：

```dart
context.assets.bytes('images/logo.webp');
MiniAppImage.asset('images/logo.webp');
```

宿主把相对路径解析到：

```text
<package-cache>/<appId>/<version>/<packageHash>/assets/...
```

并负责路径穿越检查、hash 验证、解码缓存和包版本隔离。动态字体可以在后续通过宿主封装的字体加载能力增加；第一版优先支持图片、文本、JSON 和二进制资源。

## 14. 主包与分包策略

### 14.1 第一版：一个小程序版本一个 bytecode

优点：

- 没有动态模块之间的依赖解析；
- 公共业务代码只编译一次；
- 一次注册得到完整静态路由表；
- 更新和回退的原子单位清晰。

代价是首次进入任意页面都要下载整个代码模块。对 MVP，这比一开始复刻微信分包语义更稳妥。

### 14.2 第二版：独立路由模块

如果 bytecode 体积证明需要分包，可以把 manifest 改成：

```json
{
  "routes": {
    "/pages/home": "main",
    "/pages/search": "search",
    "/pages/profile": "profile"
  }
}
```

每个模块必须：

- 有独立且唯一的 library URI 前缀；
- 只依赖宿主 `mini_app_sdk`，不直接 import 另一个动态模块；
- 自己携带其业务依赖；
- 入口只注册 manifest 分配给自己的页面。

这种模型更接近“独立分包”。需要共享大量 Dart 业务代码的普通分包会引入编译、重复代码和加载顺序问题，不应作为第一版目标。

资源可以比代码更早拆分：主 bytecode 保持一个文件，按页面组单独下载大图片或数据包，通常能以更低复杂度改善首次打开体积。

## 15. 错误模型和可观测性

统一错误类型，不把底层异常直接泄漏给 Router：

```text
releaseNotFound
incompatibleRuntime
downloadFailed
integrityFailed
installFailed
bytecodeLoadFailed
invalidEntrypoint
registrationMismatch
routeNotFound
capabilityDenied
```

统一记录以下阶段：

```text
route.request
release.resolved
package.cacheHit
download.start/end
verify.start/end
install.end
ddm.load.start/end
module.register.end
page.firstFrame
```

关键维度包括 `appId/version/runtimeId/packageHash/path/cacheHit`。模块加载或入口注册失败后，要区分“包尚未进入 VM，可安全重试”和“library 已加入进程但注册失败，只能换版本或等冷启动”的情况。

## 16. 测试 seam

`MiniAppManager` 的 interface 同时是主要测试面。其内部需要这些可替换 adapters：

- HTTP Release Catalog / in-memory catalog；
- HTTP Artifact Transport / local-memory transport；
- 文件 Package Store / 临时或内存 store；
- 真实 DDM Runtime Adapter / fake runtime adapter。

普通单元测试通过 fake DDM adapter 返回预制 `MiniAppInitializer`，验证完整的下载、校验、注册、路由和版本状态机。只有少量集成测试需要真实 DDM Engine。

必须覆盖的行为：

- 两次并发打开同一路由只下载、加载一次；
- 缓存包离线可打开；
- 签名、hash 或 `runtimeId` 不匹配时不进入 DDM loader；
- bytecode 返回错误类型或注册未声明路由时不提交注册表；
- 新版本下载完成后，旧 session 继续运行旧版本；
- 新 session 使用新版本；
- 回退后新 session 使用上一稳定版本；
- 同一版本不会在同一进程重复调用 `loadModuleFromBytes`；
- 多次加载不同版本后记录内存增长。

## 17. MVP 纵向切片

不要先实现管理后台、增量包或复杂分包。第一个完整切片只做：

1. `hello` 小程序，包含 `/home` 和 `/detail` 两个动态 Flutter 页面。
2. Builder 生成一个含 bytecode、manifest、签名和图片的 `.fmp`。
3. 本地 HTTP server 同时提供 release metadata 和 `.fmp`。
4. 宿主执行 `open(miniapp://hello/home)`，首次下载并展示页面。
5. `/home → /detail → back` 由宿主 Router 管理。
6. 杀进程、断网后再次打开，能够从已安装包加载。
7. 发布 v2，旧 session 保持 v1；退出后重新进入使用 v2。
8. 将活动版本指针回退到 v1，新 session 再次使用 v1。

完成这个切片就能证明框架主链路，而不仅是证明 DDM 能执行 Widget。

## 18. 实现前仍需用原型确认的问题

以下问题不是重新调研 DDM 原理，而是与本框架设计直接相关的工程验证：

1. 使用不同 `--prefix-library-uris` 的 v1/v2 能否在同一进程依次加载并保持各自 StatefulWidget 状态。
2. 同一进程加载多个版本后的常驻内存增长和合理阈值。
3. 模块入口异常后，继续加载另一个唯一前缀模块是否稳定。
4. 同一业务源码针对 iOS/Android `runtimeId` 构建时，bytecode 是否完全相同；不相同则维持多产物。
5. 动态图片、JSON、字体在包更新和旧 session 并存时的资源版本隔离。
6. Android DDM Engine 如何接入当前 Flutter 构建链，达到与已验证 iOS demo 相同的自动化程度。
7. 第二版独立路由模块的公共依赖重复率，是否真的值得换取首次下载收益。

## 19. 推荐实施顺序

1. 先定义 `mini_app_protocol`：manifest、`runtimeId`、错误类型和包目录。
2. 再定义极小的 `mini_app_sdk`：Registrar、PageFactory、Context、Navigator、Assets。
3. 实现使用 fake DDM adapter 的 `MiniAppManager`，把下载到路由的状态机测试完整。
4. 将真实 `loadModuleFromBytes` 接到 adapter，复用现有 Widget DDM demo 验证注册协议。
5. 加入唯一 library URI、session 版本锁定、v1/v2 切换和回退。
6. 最后再根据真实 bytecode/资源体积决定是否需要分包。

最先需要稳定的是**包协议和宿主 SDK interface**。下载算法、CDN、缓存淘汰甚至 DDM loader API 后续都可以通过内部 adapter 替换；一旦大量小程序依赖了不合适的宿主 interface，修正成本会高得多。

## 20. MVP 实现状态

本仓库已经按第 17 节完成 iOS Simulator 纵向切片，入口见
[`ddm_demo/README.md`](../ddm_demo/README.md)。一条命令可以执行全部验收：

```bash
./ddm_demo/tool/test_mini_app_mvp.sh
```

当前实现包括：

- `mini_app_protocol`：canonical manifest、逐 payload SHA-256、开发签名、ZIP `.fmp` Builder 与带解压上限的 Verifier；
- `mini_app_sdk`：Registrar、PageFactory、PageContext、Navigator 和 Assets；
- `mini_app_runtime`：HTTP catalog/transport、版本化 release 与 package 原子缓存、single-flight、`MiniAppManager`、事务注册和版本锁定 session；候选 release 只在包校验、DDM 加载和注册全部成功后晋升为离线稳定版本；
- hello v1/v2：两个真实动态 Flutter 页面模块，各自使用唯一 library URI prefix，并把公共页面实现复用为源码依赖、分别编入各自 bytecode；
- loopback repository：提供包下载、活动版本切换和回退；
- Flutter 宿主：`miniapp://hello/home` GatePage、真实 `loadModuleFromBytes` adapter、动态 `/home → /detail` 路由与资源读取；可安全判定为“尚未进入 VM”的加载错误会清除失败 Future 并允许重试；
- 构建链：版本、build ID、module 文件和 library prefix 来自单一配置；`runtimeId` 是 Engine、Dart、platform dill、host dill、dynamic interface、编译器与编译配置共同形成的 SHA-256 兼容性指纹；
- 宿主接口：小程序只开放 `mini_app_sdk`、Dart 基础库和精确 `show` 白名单的 Material facade，不再携带旧 DDM 实验的 `host_api`。

真实 DDM Simulator 验收已经证明：新进程首次通过 HTTP 下载并实际挂载 v1 Widget；动态 `/home` 通过 `MiniAppNavigator` push `/detail`，动态详情页再 pop；同一进程随后加载 v2 时，旧 v1 session 仍能完成自己的真实详情页往返；回退后新 session 重新使用 v1；停止 server 并重启 App 后，可从磁盘缓存恢复 release 和 `.fmp`、挂载页面并再次完成路由往返。验收同时检查 hello bytecode 和 `.fmp` 没有被打入 Runner.app。

MVP 有两项有意保留的开发约束：PageFactory 在纯 Dart SDK 中返回 `Object`，Flutter 宿主在展示 seam 强制校验为 `Widget`；`DevHmacManifestSigner` 同时实现彼此分离的构建端 `ManifestSigner` 与宿主端 `ManifestVerifier`，只演示签名协议，生产宿主必须替换为只含公钥的非对称验签实现。
