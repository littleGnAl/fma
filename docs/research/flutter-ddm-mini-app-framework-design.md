# 基于 Flutter DDM 的小程序框架实现方案

> 目标：在本项目已经验证的 Flutter Dart Dynamic Modules（DDM）能力上，设计一个可以动态下载、安装、加载、路由和更新的第一方小程序框架。
>
> 本文不再重复调研 DDM 本身。DDM 能力边界以本仓库的 [DDM 产物调研](flutter-ddm-artifacts.md)、[历史 Release 包体测量](ddm-release-size-comparison.md)和[小程序运行时调研](mini-app-runtime-research.md)为前提。原始 DDM 实验工程已移除，调研结论与测量数据保留；当前可运行入口见 [MiniApp 宿主示例](../../examples/mini_app_host/README.md)。
>
> 2026-10-28 状态核对：MiniApp 四方法、Navigator、共享组件和公共实现下沉 SDK 已完成此前确认与迁移。公开接入以 [SDK README](../../pkgs/mini_app_sdk/README.md)为准；[SDK 契约记录](mini-app-sdk-contract-draft.md)中的 B1/B2/B3 是当时的确认分组，不是本轮待确认项。本期仍不考虑 reLaunch、业务清栈或隐式重建旧栈。
>
> CLI 职责、host API 版本自动写入和 `pkgs/mini_app_server/` 拆分已按确认方案实施，现行配置与命令见 [构建工具文档](../../pkgs/mini_app_tool/README.md)。本文的 Build Kit、UpdateManager、分包和资源扩展属于后续方向，不是本轮实现要求。

## 1. 结论

DDM 只能解决最后一步：**把一组新的 Dart library 加入正在运行的 Flutter App，并执行入口函数**。它不提供小程序包协议、下载、缓存、签名、路由、生命周期、版本选择或回退。

这里的目标不是复刻微信式“JS + 模板 + 视图容器”，而是建设一个 **Flutter 原生的第一方动态应用运行时**。需要对齐主流小程序的是版本治理、生命周期、能力收口、资源归属和失败兜底；Flutter Widget 直接进入宿主 Widget tree 是本方案有意保留的差异。

因此完整框架应分为三部分：

1. **宿主运行时**：路由、共享组件、包管理、DDM 加载、App 创建与 session 生命周期和宿主能力。
2. **构建与包协议**：把小程序源码编译成 bytecode，连同 manifest 和资源形成可验证的包。
3. **分发控制面**：提供版本元数据和包文件；客户端依据自己的 `runtimeId` 获取兼容产物。

第一版建议采用以下约束：

- 只加载团队内部构建和签名的第一方代码。
- 一个小程序版本编译成一个主 bytecode；其入口返回 `MiniAppFactory` 创建函数，由宿主为每次新的 session 创建一个 `MiniApp`（业务 App 对象）。
- 小程序的图片、JSON 等资源放在 bytecode 外层的小程序包中。
- 小程序只编译依赖固定的宿主 SDK；共享组件通过宿主解析提供方，不直接 import 另一个动态小程序的私有代码。
- 小程序会话启动时锁定版本；会话存活期间不混入新版本。
- 每个版本使用唯一的 Dart library URI 前缀；新版本通过“加载新代码 + 为新 session 选择创建函数”实现，不尝试覆盖旧 library。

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
| 包传输与完整性元数据 | 签名包中的 `manifest.json` |
| 小程序创建入口 | DDM 入口返回的 `MiniAppFactory` 函数，不再有公开 Definition / Config 对象 |
| App | `MiniApp`，承载一次运行的共享业务状态和生命周期 |
| 宿主运行会话 | `MiniAppSession`，关联 App、锁定版本、页面、共享组件引用和资源作用域 |
| 小程序代码包 | bytecode、manifest、assets 组成的外层包 |
| 页面代码 | `MiniApp` 提供的 `MiniPageFactory`，由宿主调用并管理页面 |
| 共享组件 | `MiniApp.componentFactory(route, args: ...)` 提供的 builder，由宿主管理挂载与资源引用 |
| JSAPI | 宿主提供的 scoped capability interfaces |
| 页面解析 | `MiniApp.pageFactory(route, args: ...)` 选择实现并验证参数，不另维护必需的完整 routes 表 |
| 分包下载 | 第一轮仍下载完整主包；未来按 route 定位分包的协议另定 |
| 生命周期 | 宿主产生事件，发送给对应 `MiniApp`；页面事件由宿主页面管理逻辑分发 |
| 版本更新 | `latest → pending → current`，session 启动时锁定 current |
| 回退 | pending 激活失败时保留 current，并从历史可用版本兜底 |

Flutter 方案不需要复制微信的“JS 逻辑层 + WebView 渲染层”。动态页面本身就是 Flutter Widget，直接加入宿主 Widget tree；需要借鉴的是包、路由、版本和能力治理，而不是渲染架构。

## 4. 总体架构

```text
构建侧
  Host Build Kit ──> MiniApp Compiler ──> signed .fma package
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
      ├── App Factory Validator & Table
      ├── Session, Component References & Lifecycle Manager
      └── Capability Broker
                  │
                  ▼
       DDM-enabled Flutter Engine
```

### 4.1 对宿主暴露一个深模块

宿主业务不应该分别调用下载器、校验器、DDM loader 和 App 创建函数表。页面打开的外部 seam 只需要一个较小的 interface：

```dart
abstract interface class MiniAppManager {
  Future<ResolvedMiniPage> resolve(MiniAppLocation location);

  Future<void> prefetch(MiniAppId appId);
}
```

`resolve` 在内部完成选版、下载、校验、安装、加载、创建函数类型校验、App 创建和带参数的页面解析。宿主 Router 只处理三类结果：加载中、可展示页面、可展示错误。上述 manager interface 是宿主内部运行管理的概念示意，不是要求普通业务自行调用；实际 Navigator 接入与共享组件消费的公开签名已集中到 [SDK 草案第 5、6 节](mini-app-sdk-contract-draft.md)。普通业务不取得 ResolvedMiniPage 或提供方 App 后自行挂载，组件出口也不假装由原 MVP 的 resolve 已经实现。

`prefetch` 只负责选版、下载、校验和安装，不调用 DDM loader。这样预下载不会把暂时不用的 Dart library 永久加入当前进程；真正请求页面或共享组件时，才完成进程内加载和创建函数类型校验。

复杂的 Release Resolver、Package Manager 和 DDM Runtime Adapter 都是 `MiniAppManager` 的内部 seams，不应泄漏到普通页面调用方。

SDK 同时封装默认宿主装配：普通宿主提供配置、安装 SDK 宿主 Widget、调用 SDK 导航，不复制 demo 中的 catalog/缓存/验签/loader 构造链，不自行实现 Gate、Navigator 或 session 清理。差异化 adapter 可以替换，但不是每个宿主必须手写的接入步骤。现有创建与安装入口为 `MiniAppManager.http` 和 `MiniAppHost`，用法见 SDK README。

### 4.2 建议的代码布局

2026-11-17 目录状态：公共基础能力统一放在 `pkgs/`，按 SDK、公共协议、构建工具和后台服务划分 package；各包不依赖 `examples/`。`examples/` 保留业务页面、业务 UI 导出、接入配置、发布演示和集成验收编排。SDK 的公开 interface 小而稳定，内部承载通用运行实现；Material 白名单由示例作为业务 UI 定义维护。目录与运行入口见[根 README](../../README.zh-CN.md#目录)。

```text
pkgs/
  mini_app_sdk/
    lib/mini_app_sdk.dart       # 小程序业务使用的稳定 interface
    lib/mini_app_host.dart      # 宿主创建/安装及必要配置入口
    lib/src/                   # 运行管理、路由绑定、启动 UI、组件挂载、DDM 与 I/O 实现
    test/runtime/              # 通过公开宿主入口验证运行时适配器
  mini_app_protocol/           # 公共包/manifest/签名协议，供 SDK、CLI 和服务端复用
  mini_app_tool/               # bytecode 编译、组包、签名
  mini_app_server/             # 独立的包存储、版本发布与下载服务
  dynamic_modules/             # 固定 Dart SDK 对应的 DDM loader
tool/
  mini_app.sh                  # CLI 包装入口
  test.sh                      # 仓库验证脚本
examples/
  mini_app_host/               # 只配置与调用 SDK，不提供通用框架实现
  mini_app_material/           # 示例宿主与动态包共用的业务 UI 白名单
  mini_apps/example_shared/    # Example A/B 共用的示例业务源码
  mini_apps/example_a_v1/      # Example A v1 动态包及资源
  mini_apps/example_a_v2/      # Example A v2 动态包及资源
  mini_apps/example_b/         # Example B 动态包、页面与共享组件
```

宿主运行实现与适配器测试统一位于 SDK，宿主导入 `mini_app_sdk/mini_app_host.dart`，loader 由 SDK 依赖和调用。示例通过 `package:mini_app_material/mini_app_material.dart` 共享业务 UI 白名单，宿主的 dynamic interface 使用相同 library URI。新增宿主维护自己的 UI 开放策略，无需复制框架基础实现。服务端与 CLI 分别实现各自职责，通过公共协议对接；通用服务实现和测试归 `pkgs/mini_app_server/`，示例脚本负责启动和调用。根 `tool/` 负责仓库开发检查及固定工具链的启动。包协议、CLI 和服务端不依赖 Flutter UI。dynamic interface 仍只批准业务所需类型，不因宿主实现下沉就开放 loader、文件访问或内部管理表。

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

因此 session 级业务状态应放在每次创建的 `MiniApp` 中，页面局部状态由对应 Widget 管理，不应依赖“退出小程序后 static 一定清空”。若未来要隔离不可信逻辑，需要另做 isolate + 消息协议或声明式 UI renderer；该模式不能直接复用返回 live Widget 的 interface。

## 5. 小程序包格式

建议定义独立扩展名，例如 `.fma`（Flutter Mini App），第一版可使用 ZIP 容器：

```text
hello-1.2.0.fma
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
  "schemaVersion": 2,
  "appId": "com.example.weather",
  "version": "1.2.0",
  "buildId": "20260826.3",
  "runtimeId": "sha256:...",
  "hostApiVersion": 2,
  "modules": {
    "main": {
      "file": "modules/main.bytecode",
      "sha256": "...",
      "size": 48321,
      "libraryPrefix": "miniapp/com.example.weather/1.2.0/20260826.3"
    }
  },
  "assets": {
    "images/logo.webp": {"sha256": "...", "size": 12084},
    "data/cities.json": {"sha256": "...", "size": 9801}
  }
}
```

设计要求：

- Release Metadata 负责声明 `.fma` 文件 URL、总大小和归档 hash。
- `manifest.sig` 对规范化后的 `manifest.json` 签名。
- manifest 中每个 payload 都带 hash 和大小，安装时逐项验证。
- `appId`、版本、payload 和 runtime 兼容关系以签名 manifest 为准。
- 页面与共享组件由 `MiniApp` 的工厂方法解析，应用生命周期由同一 App 承载；manifest 不重复维护第二套出口映射。默认入口不在四方法协议中，见第 7.4 节。
- capability 授权由宿主策略和 scoped interface 执行；本版不借删除 Config 取消权限，也不承诺尚未定义的启动前需求预检。
- 缓存 key 至少包含 `appId + version + runtimeId + packageHash`。

## 6. 构建流程

### 6.1 后续方向：Host Build Kit

当前 MVP 通过显式的 `--host`、`--module` 读取工程，自动执行 `pub get`，再生成宿主 `host.dill` 和模块 bytecode。当前不要求创建或下载 Build Kit；输入、配置和产物以 [mini_app_tool](../../pkgs/mini_app_tool/README.md) 为准。

未来若需要脱离宿主源码独立分发构建环境，可以保存供后续小程序编译使用的 Build Kit。以下是规划示意，尚未实现：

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

当前 Builder 从本次指定的宿主工程和固定工具链取得编译输入，调用已验证的 Flutter DDM 编译链；各工程使用自己的实际依赖解析结果。示意命令如下，实际参数由工具生成：

```text
dart2bytecode
  --target flutter
  --platform <platform_strong.dill>
  --import-dill <host.dill>
  --validate <dynamic_interface.yaml>
  --prefix-library-uris <unique app/version/build prefix>
  <module entrypoint.dart>
```

之后执行：

1. 收集 bytecode 与静态资源；
2. 生成 manifest 和逐文件 hash；
3. 使用发布密钥签名 manifest；
4. 生成 `.fma`；
5. 写入本地产物与各版本包清单；后续上传和服务端发布分别处理，`build` 不选择发布版本。

同一个业务版本可以拥有多个 `runtimeId` 产物，以兼容仍在线的不同宿主版本。是否能够在 iOS 和 Android 之间复用同一 bytecode，应由构建结果和真机测试确认；第一版按 `runtimeId` 独立构建，内容相同再由存储层按 hash 去重。

## 7. 简化的 App 与共享组件协议

2026-09-08 起按讨论简化协议：移除 `MiniAppDefinition`，由 `MiniApp` 直接提供带参数的页面工厂和共享组件工厂，并保留应用生命周期与关闭方法；不以 `MiniAppConfig` 替代包装。该协议已迁移到 SDK，以下保留设计说明，现行公开签名以 SDK README 和 SDK 契约记录为准。

2026-09-09 继续收敛上下文：页面和共享组件都接收 `MiniPageContext`；它仅保留所属 App 的 scope。导航不再作为 context 字段传递，改由 MiniApp 框架统一提供 `MiniAppNavigator.of(BuildContext)`，见第 7.6 节。

2026-09-10 继续收敛打开流程：缓存检查、按需准备、启动 UI、App 获取与最终页面跳转统一封装在 `MiniAppNavigator` 内部，业务不选择快慢路径。保留单一 `push`，通过可空的 `appId` 区分应用内导航与显式目标 App 的打开。启动 Widget 的宿主定制入口命名为 `splashWidgetBuilder`，不增加包内 `MiniApp` 的方法，见第 9 节。

2026-09-14 确认返回值约定：`push<T>` 对齐 Flutter 的页面结果语义，准备失败通过同一 Future 的错误分支报告，用户在 splash 阶段返回则取消此次打开并返回 null。原地重试、splash 替换和导航排队均为内部实现，不额外向业务暴露打开任务对象，见第 7.7、9.5 节。

2026-09-14 确认共享组件的默认导航绑定：提供方 A 的组件嵌入使用方 B 时，`MiniAppNavigator.of(context)` 默认绑定 A；省略 appId 打开 A 的页面，显式传入 B 的 appId 打开 B 的页面。该规则不因组件的嵌入位置变化，见第 7.6 节。

2026-09-16 将剩余 scope、事件、宿主安装、组件消费和错误参数集中成 [SDK 契约草案](mini-app-sdk-contract-draft.md)。行业对齐方向继续沿用，但本期排除 reLaunch 及隐式清栈；未确认的具体字段与页面行为不能提前写入实现。

### 7.1 公共接口

```dart
import 'dart:async';
import 'package:flutter/widgets.dart';

// 创建某次运行的 App，不是包含配置的应用定义对象。
typedef MiniAppFactory = MiniApp Function(MiniAppScope scope);

// 页面和共享组件统一接收所属 App 的运行上下文。
typedef MiniPageFactory = Widget Function(MiniPageContext context);

typedef MiniPageSharedComponentFactory = Widget Function(
  MiniPageContext context,
);

abstract interface class MiniPageContext {
  MiniAppScope get scope;
}

abstract interface class MiniApp {
  MiniPageFactory pageFactory(String route, {Object? args});

  FutureOr<void> onLifecycle(MiniAppLifecycleEvent event);

  FutureOr<void> close();

  MiniPageSharedComponentFactory componentFactory(
    String route, {
    Object? args,
  });
}
```

这里采用 `Object?` 可选具名参数，使无参数页面可以直接调用；业务负责验证和解析 args。两个方法返回 factory，而不是已挂载的 Widget / Element / State。`MiniAppScope` 与生命周期事件的完整字段见 [SDK 契约第 2、3 节](mini-app-sdk-contract-draft.md)，这些类型已由 SDK 提供。

`MiniPageContext.scope` 始终属于 UI 实现的提供方 App；它不重复维护 `appId/version/sessionId/assets`，这些信息统一从 scope 读取。route 和 args 已传给工厂，因此 context 不再持有另一份 path/query。组件复用这个类型不意味着组件成为页面。Flutter 的 `BuildContext` 仍由 Widget 自己的 `build` 或 Flutter builder 获得，不能与 `MiniPageContext` 混用。

页面 route 与组件 route 是两个独立命名空间，例如 `/detail` 和 `/product-card`。`componentFactory` 的 route 是公开组件标识，不自动加入页面栈，也不意味着允许其他 App 任意取得提供方内部页面。保留用户提出的 `MiniPageSharedComponentFactory` 命名；它在语义上是共享组件 builder，不是 Page builder。

### 7.2 移除 Definition 后如何创建 App

DDM 入口仍无参数并返回 `Object?`，但返回值改为一个创建函数。建议动态代码提供顶层函数，避免创建函数意外捕获某次运行的 scope 或业务状态：

```dart
@pragma('dyn-module:entry-point')
Object? dynamicModuleEntrypoint() => createApp;

MiniApp createApp(MiniAppScope scope) => ShopApp(scope);
```

宿主加载与启动的关键步骤示意：

```dart
final result = await ddmRuntime.load(bytes);
if (result is! MiniAppFactory) {
  throw const InvalidMiniAppEntrypoint();
}

// 进程内按不可变产物身份缓存 result；不缓存业务 App 或资源 bytes。
final createApp = result;

// 只在开始一次新的运行时调用；恢复和内部导航复用原 App。
final app = createApp(scope);
```

`MiniAppFactory` 只是函数签名，不是把 Definition 换名后重新引入。需要保留它的原因是：同一 bytecode 在进程内只加载一次，但 App 关闭后再次打开仍应创建新业务对象。不能为了获得新 App 反复调用 DDM loader，也不能把首次返回的已关闭 App 当作永久单例复用。

`MiniAppScope` 仍由宿主创建，关联已验证的 `appId/version/packageHash`、本次运行、资源访问与授权能力。磁盘安装句柄在宿主内部；业务只取得受控资源 interface，不直接持有整个下载归档。创建函数可以跨运行复用，scope 和业务 App 不可以因此跨运行共享。

### 7.3 route、args 与 builder 的职责

```dart
final pageBuilder = app.pageFactory(
  '/detail',
  args: const {'id': '42'},
);
final page = pageBuilder(pageContext);

final componentBuilder = providerApp.componentFactory(
  '/product-card',
  args: const {'id': '42'},
);
final component = componentBuilder(componentContext);
```

以上只展示 factory 的调用；实际代码必须通过宿主管理的页面或组件包装器挂载，不能绕过 session、版本和资源引用管理。

- `pageFactory/componentFactory(route, args)` 选择出口并验证参数，返回捕获本次参数的 builder。
- builder 构造 Widget，可能因 Flutter 重建而重复执行；不能把 App 启动、网络请求或引用计数增减放进 builder。
- args 不重复加入 builder 的参数或另一份配置。外部 URI 的 query 可以转换为字符串 map 传给 args；来自程序内调用的 args 可以是双方约定的不可变数据或宿主 SDK 中的共享 DTO，不能依赖提供方私有 Dart 类型。
- `Object?` 本身不保证可序列化、不可变或安全。调用者与业务要约定参数语义；异步加载期间不得默默改变同一可变参数对象。组件 props 更新时重新解析新 args，不能只按 route 缓存捕获旧 args 的 builder。
- 未知页面、未知组件和非法参数分别作为 `routeNotFound/componentNotFound/invalidArguments` 请求错误处理，不把合法包仅因一次不支持的请求而隔离成坏版本。具体异常类型已列入 [SDK 草案第 7 节](mini-app-sdk-contract-draft.md#7-错误与外部-uri-适配草案)，先确认再迁移。

### 7.4 原配置职责的去向

- **路由实现与校验**：不再强制维护独立的完整 routes 集合；App 的工厂解析是实现来源。宿主仍先检查路径语法，再由 App 拒绝不存在的出口。不把路由搬回 manifest，也不恢复全局 `registerPage`。
- **默认入口**：这四个方法不声明默认入口。调用方显式提供 route；`/` 只在 App 自己实现时作为普通路由使用，不推断默认首页。该规则已随 [SDK 契约 B3](mini-app-sdk-contract-draft.md#9-设计确认清单与下一阶段门槛)确认，不恢复 Config 或 routes 表。
- **能力需求**：不再通过 Config 做完整的启动前需求预检。授权仍由宿主策略和 scoped capability 在实际使用时执行；删除声明不等于取消权限。若以后确实需要提前拒绝缺少能力的包，再单独确定发布元数据或协商方式。
- **包信息**：身份、版本、完整性与 runtime 兼容继续来自签名包和 release 元数据，不由 App 改写。
- **分包定位**：第一轮仍是单主 bytecode。没有完整 routes 表时，不能宣称宿主已经能在加载前按任意 route 选择分包，见第 14 节。

### 7.5 共享组件的运行归属

把 `componentFactory` 放在 `MiniApp` 上意味着：即使只使用组件，也需要先创建或复用提供方的 App。这个 App 可以没有独立页面，但仍有自己的业务状态、scope 与生命周期；不需要为此打开它的首页。共享的是公开 UI 实现，不是同一个已经挂载的 Widget / State 实例。

宿主必须负责以下事情，不能要求使用方直接保存另一个 App 对象并自行调用或关闭：

1. 解析提供方身份和版本，准备包与创建函数，再取得提供方 App；下载发生在宿主异步准备阶段，四个业务方法不直接负责 I/O。
2. 在获取 builder 前取得资源使用引用，挂载期间持续持有；取消、失败、卸载时都要归还。相同组件的两次挂载分别计数，不能在每次 `build` 时计数。
3. 将组件的 `MiniPageContext.scope` 绑定到提供方的 App 和锁定版本，不能误用使用方的 package assets。组件另在自己的 Flutter `build` 中取得 `BuildContext`，并通过框架注入的导航绑定调用 `MiniAppNavigator.of(context)`；Flutter 树位置本身不是资源或授权身份。
4. 管理提供方 App 的可见性与结束条件。仅在它没有页面、共享组件或未完成的有效操作引用，并且宿主决定结束该次运行时，才能调用 `close()` 并释放该运行拥有的资源引用。
5. 组件参数更新、退出后再次打开和版本更新都不能意外复用已关闭 App、旧 args 或错误版本的资源。

**行业对齐基线**：按插件的使用方作用域，采用“使用方 session + 提供方不可变版本”作为提供方 App 的复用范围；同一范围内多个组件可以共享 App 状态，不同使用方不自动合并，也不自动借用用户独立打开的提供方 App。这是本项目对行业模式的映射，不是厂商公开的缓存算法。显式 appId 的运行选择、按使用方锁定提供方版本及循环依赖处理，分别收敛到 [SDK 草案第 4.2、6 节](mini-app-sdk-contract-draft.md)，不再泛化为“组件实例策略全部未知”。

组件本身使用 Widget 的挂载、更新和卸载生命周期，不伪造 `pageLoad/pageUnload`；提供方 App 接收宿主管理的应用生命周期。默认导航来源为提供方 App；可见性聚合、退出时的引用处理与返回权限见 [SDK 契约第 3、4、6 节](mini-app-sdk-contract-draft.md)，已纳入此前 SDK 迁移。

### 7.6 框架统一提供 Navigator.of 风格的导航入口

业务 Widget 在 Flutter 的 `build(BuildContext context)` 或其回调中使用以下目标调用形式：

```dart
// 省略 appId：当前 Navigator 绑定的小程序内跳转。
MiniAppNavigator.of(context).push(
  '/detail',
  args: const {'id': '42'},
);

// 指定 appId：通过同一入口打开目标小程序的页面。
MiniAppNavigator.of(context).push(
  '/detail',
  appId: 'com.example.shop',
  args: const {'id': '42'},
);

MiniAppNavigator.of(context).pop();
```

这里的 context 是 Flutter `BuildContext`，不是传给 UI factory 的 `MiniPageContext`。导航入口由 MiniApp SDK / 运行时统一提供，不要求业务实现 `MiniApp` 时创建导航器，也不为四方法协议增加 navigator getter。

2026-09-10 确定 `push` 的目标参数：位置参数为 `String route`，可选具名参数为 `String? appId` 和 `Object? args`。保留单一方法，不再另设应用内 / 跨 App 两个打开方法，也不要求调用方先构造公共目标对象。返回值采用 2026-09-14 确认的第 7.7 节约定。

- `appId == null`：在该 Navigator 已绑定的 App 会话内解析 route，沿用其锁定版本；“当前 App”不是全局栈顶页面或可变的 `currentApp`。
- `appId != null`：进入显式目标 App 的打开流程，route 属于该目标 App。Navigator 内部负责权限检查、包准备、App 获取及页面跳转；传入 appId 不等于强制重新下载或创建新实例。
- 未绑定 App 的宿主入口必须显式提供 appId，不能省略后猜测目标。宿主绑定的安装签名见 [SDK 草案第 5 节](mini-app-sdk-contract-draft.md#5-宿主接入与-splashwidgetbuilder-草案)。
- 空字符串 appId 是无效参数，不作为 null 的别名。显式目标（包括相同 appId）的运行选择与无清栈的页面行为已按 [SDK 契约 B1](mini-app-sdk-contract-draft.md#42-b1本期页面行为与显式-appid-的默认草案)确认；根页返回按 B2 执行。

业务只提交导航请求，不检查 `.fma` 是否缓存，不手动调用 prepare、展示启动页或取得 App 后再调用 Flutter Navigator。`MiniAppNavigator` 内部决定是否展示 `splashWidgetBuilder` 创建的启动 Widget，委托包管理与运行时完成准备，取得目标 App 后调用页面工厂并提交导航。这里的内部处理指对调用方封装整个流程，不要求把下载、校验和 DDM 加载的实现都搬进导航类。

“全局”指统一的访问入口和宿主路由管理，并不要求所有调用都依赖一个可变的 `currentApp`。框架在页面、共享组件的宿主包装器中注入导航绑定；`of(context)` 查找最近的框架绑定，由它确定调用来源 App、锁定版本以及展示位置。具体实现可以使用框架内部的 InheritedWidget，底层仍由宿主 Router 维护页面栈；组件的绑定不需要额外创建一个 Flutter Navigator 或 Page。

2026-09-14 已确认共享组件默认绑定提供方 App：A 的组件嵌入 B 时，框架在组件包装器中注入提供方 A 的 App 会话和锁定版本，同时保留 B 页上的导航发起位置。

- 组件内部的 `MiniAppNavigator.of(context).push('/detail')` 在 A 的会话内解析路由，与组件的 `MiniPageContext.scope`、资源和业务状态归属一致；不会因为组件嵌入 B 而改为解析 B 的同名页面。
- 打开使用方 B 的页面时，沿用同一 `push` 并显式传入 B 的 appId；不新增提供方 / 使用方专用导航方法。
- 组件外部的 B 页面仍绑定 B。组件的局部绑定不改写 B 的导航来源，也不改写全局“当前 App”。

```dart
// context 来自 A 的共享组件包装器下方的 Widget，组件嵌入在 B 的页面中。
final navigator = MiniAppNavigator.of(context);

// 默认打开提供方 A 的页面，沿用该组件所属 A 会话的锁定版本。
navigator.push('/detail');

// 显式打开使用方 B 的页面。
navigator.push('/detail', appId: 'B');
```

这样组件内部的默认路由含义不会随嵌入位置改变。页面栈仍由宿主 Router 管理，不需要为共享组件新建 Flutter Navigator 或 Page。appId 只指定目标应用身份，不绕过权限检查。返回权限采用微信插件的参照，组件不能直接 pop 使用方页面；具体页面映射与根页返回已按 [SDK 契约 B1、B2](mini-app-sdk-contract-draft.md#9-设计确认清单与下一阶段门槛)确认并迁移。

包装器下方的 Widget 才能通过自己的 BuildContext 查询到绑定，不能使用包装器上方的 context。没有有效绑定时应明确报错，不静默回退到另一个 App 或宿主根导航器。调用方保存的导航句柄也必须在所属页面或组件卸载后失效；宿主在每次操作和异步准备完成时检查绑定是否仍有效，取消的导航不能因下载稍后完成又打开页面。

应用生命周期回调中没有 BuildContext 时，不借机增加一个隐式全局“当前 App”；这类无 UI 上下文导航如果确有需求，另行定义显式目标或会话入口。

### 7.7 push 与 pop 的结果约定

2026-09-14 确认：对外保留一个 `Future<T?>`，代表本次目标页面的结果，不额外暴露包含“打开完成 / 页面关闭”两个 Future 的任务对象。下面列出已实现的实例方法；`of(BuildContext)` 接入与 SDK 迁移也已完成，当前公开接口以 SDK README 为准。

```dart
abstract interface class MiniAppNavigator {
  Future<T?> push<T extends Object?>(
    String route, {
    String? appId,
    Object? args,
  });

  void pop<T extends Object?>([T? result]);
}
```

正常返回与 Flutter 对齐：本次目标路由被 pop 时，Future 返回对应的 result，而不是在包下载完成或页面打开时完成。[Flutter：Navigator.push](https://api.flutter.dev/flutter/widgets/Navigator/push.html)

- **准备与展示**：包准备完成、App 创建、页面入栈和首帧均不完成页面结果 Future；它也不作为版本健康检查的完成信号。
- **页面返回**：成功 pop 本次目标页面后，Future 返回与该次 `push<T>` 类型相符的 result；未传结果时返回 null。子页面的 pop 只完成子页面自己的 Future，不完成仍在栈中的父页面 Future。
- **启动阶段取消**：用户在 splash 阶段返回时，取消此次打开并以 null 完成 Future；即使共享下载稍后完成，也不能再为该请求打开页面。null 不额外区分无结果返回与用户取消。
- **最终准备失败**：可捕获的下载、校验、代码加载、App 创建或页面解析错误，经内部恢复策略仍无法继续时，通过同一 Future 的错误分支报告，调用方可用 try/catch 处理；不能把失败伪装成 null。具体异常类型见 [SDK 草案第 7 节](mini-app-sdk-contract-draft.md#7-错误与外部-uri-适配草案)，继续区分请求错误与包 / 运行故障。
- **原地重试**：如果仍允许在同一次打开中重试，原 Future 保持等待；重试成功后继续等待目标页面结果。Future 已经因最终失败结束后，再次打开属于新请求，不能让旧 Future 恢复等待。
- **单次完成**：同一请求在页面返回、最终失败或取消时只完成一次；取消与下载成功的竞态不能造成重复完成或晚到 push。

启动阶段的取消和准备错误是本框架补充的约定，不是 Flutter 原生 Navigator 提供的下载行为。目标页开始运行后的普通业务异常也不会自动成为导航 Future 的准备错误。跨 App 使用相同的页面结果契约，不把它改成等待 `MiniApp.close()`；根页返回的衔接见 SDK 草案 B2。本期不引入 reLaunch/业务清栈，因而不把“清栈如何完成所有旧 Future”作为本期必须实现的行为；正常返回、宿主移除页面与 splash 过渡的收尾仍须正确。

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

模块不应直接获得 `dart:io`、MethodChannel、插件实例或任意文件路径。资源和后续设备能力通过所属 App 的 scope 提供，导航通过框架统一入口取得，不再在 `MiniPageContext` 平铺一组 getter：

```dart
pageContext.scope.assets.bytes('images/logo.webp');
MiniAppNavigator.of(buildContext).push('/detail');
```

这些能力由宿主创建并绑定调用主体；http、storage 等具体 scope interface 仍需后续定义，下面只约束它们的实现职责：

- `http` 自动检查宿主策略允许的域名和 capability；该策略的发布配置形式尚未纳入本文最小 manifest；
- `storage` 自动加小程序命名空间和配额；
- `assets` 只能访问当前已安装包中的文件；
- `MiniAppNavigator.of` 取得与当前挂载绑定的框架导航入口，不直接交出可任意操作宿主根页面栈的 `NavigatorState`；
- 原生插件全部静态集成在宿主，通过窄 interface 转发。

dynamic interface 是编译期可见性控制，不是真正沙箱。即使类型列表很窄，也不能把拥有无限权限的宿主对象间接交给模块。

## 9. 路由与按需下载

外部入口保留如下链接表示；普通业务导航使用第 7.6 节的 `push(route, appId: ..., args: ...)`，不要求先拼接 URI：

```text
miniapp://<appId>/<path>?<query>
```

例如：

```text
miniapp://com.example.weather/pages/detail?city=shanghai
```

外部 URI 适配解析目标 appId、页面 path 和 query，再转为导航请求；规则见 [SDK 契约第 7 节](mini-app-sdk-contract-draft.md#7-错误与外部-uri-适配草案)：query 转为字符串 map，拒绝重复键。不改变业务 `push` 中省略 appId 表示应用内导航的约定。

### 9.1 统一打开入口与冷启动

2026-09-10 确认：以下流程均由 `MiniAppNavigator` 内部处理，业务不感知缓存和加载分支，也不直接操作 `MiniAppGatePage`。原有“所有外部打开都先 push GatePage”的 MVP 实现不作为目标协议要求。

1. 接收导航请求并绑定发起位置。appId 为 null 时，使用 Navigator 绑定的存活 App 及锁定版本；非 null 时按显式目标 App 打开流程处理，是否恢复已有运行由实例策略决定。只有开始新运行时才由 Release Resolver 选择目标版本与 runtimeId 产物。
2. 检查所需包和 App 的准备状态。已有存活且就绪的 App 时直接打开目标页；冷 App 由内部 splash 等待准备。仅磁盘缓存命中仍可能需要本地校验、加载和初始化，不能等同于 App 已就绪。
3. 缺少缓存包时，由 Package Manager 下载整包，校验归档大小、hash、manifest 签名和逐文件 hash，再原子写入 `.fma` 磁盘缓存。缓存命中时重新校验并跳过下载；当前不展开为磁盘资源目录，也不另建 installed index。
4. 如果当前进程还未加载对应产物，读取 main.bytecode、调用 DDM Runtime Adapter，取得并校验 `MiniAppFactory`；已加载则复用创建函数，不再次加载同一 bytecode。
5. 只在需要新运行时调用 `createApp(scope)`，由 `MiniAppSession` 关联 App、锁定版本和资源作用域；恢复与内部导航不为每个页面新建 App。
6. 内部调用 `app.pageFactory(path, args: ...)` 解析请求，通过框架包装器调用页面 builder 并挂载目标 Widget，保留 scope、导航绑定和资源引用管理。
7. 没有展示启动 UI 时直接提交目标页面的 push；已经展示时将其替换为目标内容，不在目标页下方留下可返回的启动页记录。启动 Widget 不属于小程序业务路由，也不触发目标业务页面的生命周期。

下载、初始化或页面解析失败，以及用户取消时的收尾，均由导航流程处理，不要求业务手动清理启动 UI。异步准备结束后必须再次检查请求与发起位置是否有效；已取消的打开不能因下载稍后成功而自动 push 页面。

### 9.2 已缓存和已加载

- **已安装但未加载**：跳过包下载与安装，仍要读取 bytecode、取得并校验创建函数，再按运行归属创建 App。`.fma` 已下载不是业务对象已经存在的证明；这些差异由 Navigator 内部消化。
- **当前进程已加载**：直接复用对应的 App 创建函数记录，为新 session 创建新的 `MiniApp`，绝不能再次加载同一 bytecode。恢复仍存活的 session 时复用原 App；App 就绪后内部直接取得目标页面并 push，无需强制展示启动 UI。
- **相同包并发请求**：共享一个 single-flight Future，避免重复下载和加载同一创建入口。
- **用户撤销打开请求**：无论是否展示启动 Widget，都取消本次导航等待并释放本次操作的资源引用；共享下载可根据策略继续成为预取任务，但完成后不再打开本次目标页。
- **后台预取**：只推进到 `installed`，不推进到 `loaded`；否则无法卸载的 DDM library 会无谓占用当前进程内存。

### 9.3 路由所有权

页面栈永远由宿主 Router 管理。动态模块只能通过 `MiniAppNavigator` 请求：

- 小程序内部 `push/pop`；
- 跨小程序跳转；
- 返回宿主页面。

宿主负责把每次目标路由绑定到具体的 `appId/version/path`；第一轮 module 固定为 main。共享组件同样先由宿主准备提供方，之后调用 `componentFactory`，但不因此新增 Page。本期不提供 replace、reLaunch 或隐式清栈；具体页面返回适配见 SDK 草案。未来按 path 定位分包需补充协议，不能在移除 routes 配置后继续假定该能力已具备。

### 9.4 启动 Widget 定制：splashWidgetBuilder

宿主在接入 MiniApp 框架时注册 `splashWidgetBuilder`，由 `MiniAppNavigator` 在需要展示启动 UI 时调用。该入口返回 Widget，不是业务页面工厂，也不注册为一条业务 route；不再使用此前讨论中的 `launchPageBuilder` 命名。

builder 只负责构造启动 UI，可按宿主可用的目标信息定制外观；是否展示、准备任务、取消、重试与最终导航仍由框架管理，不能在 Widget 的 build 中启动下载或自行 push 目标页。完整参数、重试/取消有效期及 MiniAppHost 安装方式已列入 [SDK 草案第 5 节](mini-app-sdk-contract-draft.md#5-宿主接入与-splashwidgetbuilder-草案)，必须先确认，不能留到实现时临时改变业务 interface；不引入新的 Definition / Config 包装对象。

该 builder 的实现必须在加载目标 `.fma` 前已经可用，因此由宿主提供，不放在包内 `MiniApp` 对象上。`MiniApp` 的四方法协议保持不变。

### 9.5 准备阶段与页面结果的内部衔接

2026-09-14 确认以下约束，业务仍只取得第 7.7 节的页面结果 Future：

- **splash 不是结果归属页**：不能直接把临时 splash 路由的 Future 返回给业务。若内部使用路由替换，Flutter 会完成被替换的旧路由 Future；框架必须保持本次打开与目标业务页结果的关联，替换 splash 不能被当作业务页已经返回。若采用同一承载位置切换内容，也应遵守相同语义。[Flutter：NavigatorState.pushReplacement](https://api.flutter.dev/flutter/widgets/NavigatorState/pushReplacement.html)
- **队列不等待页面关闭**：准备、入栈处理与页面结果等待是不同阶段。当前导航的准备和入栈处理结束后，应允许队列处理下一条导航，不能一直 await 对外的 `push<T>` Future，否则当前页未关闭时无法继续打开下一页。行业对齐草案按同一导航域有序提交、不同有效 push 不合并页面结果处理，见 [SDK 草案第 4.4 节](mini-app-sdk-contract-draft.md#44-有序提交与取消)。
- **共享准备不共享页面结果**：下载 / 加载可以 single-flight，但每次有效 push 的结果关联独立维护；取消一个请求不能取消另一个仍在使用共享准备结果的请求。
- **终止后的收尾**：最终失败或取消时结束本次操作、释放其资源引用，并阻止其后续异步回调改变页面栈；原地重试则保留同一请求的等待状态。是否继续保留共享下载仍由包管理策略决定。

## 10. 安装状态与加载状态必须分开

```text
包状态：
absent → resolving → downloading → verifying → installing → installed

进程状态：
notLoaded → loading → loaded → activeSessions(n) → idle
                  └→ rejected
```

磁盘缓存可以删除，但当前进程已经加载的 Dart library 不能因此消失。反过来，磁盘上已经安装的包也不代表当前进程已经有可调用的 page factory。

建议分别维护：

```text
InstalledPackageIndex   # 磁盘事实
LoadedModuleTable       # 当前进程已加载的 App 创建函数与最小产物元数据
ActiveSessionTable      # 仍存活的 App、锁定版本、页面、组件引用及资源作用域
```

`LoadedModuleTable` 和加载 single-flight 至少应以 `runtimeId + appId + version + buildId + packageHash` 为 key。只用业务版本号不足以区分重新构建的产物，也无法防止把不同宿主运行时的创建函数错误复用。

将三者混成一个 `isLoaded` 布尔值会导致更新、回退和并发导航出现错误。

### 10.1 App 结束后的“逻辑卸载”

宿主通过 session 管理 `MiniApp`、页面及共享组件引用。当宿主明确结束本次运行，相关页面和组件均已卸载，并且正在准备 UI 的操作已完成或取消时：

1. 对存在的页面发出相应 `pageUnload`；完成组件解绑，按可见性状态发出必要的 `appHide`，最后发出一次 `appClose`；
2. 调用 `MiniApp.close()`；
3. 移除该 App 的页面与组件 builder、挂载记录，并释放 session 对 App 的引用；
4. 关闭其 capability、网络、存储和事件订阅；
5. 释放 Widget、运行上下文及该次运行持有的资源引用；只有没有其他消费者引用的解码缓存与原始 bytecode/asset buffers 才能回收；
6. 磁盘仅保留经过校验的 `.fma` 或已安装文件，供下次打开复用。

隐藏页面或 App 切后台只改变可见状态，普通页面/组件过渡中的瞬间引用变化也不能直接判定 App 结束。“所有页面关闭”不是充分回收条件：组件或有效准备操作可能仍在使用资源。行业对齐方向为宿主可保留空闲 App 供热恢复，引用归零表示可回收而不是必须立即 close；隐藏但仍挂载的页面/组件继续持有资源。正常结束顺序集中见 SDK 草案第 3 节，具体保活预算由宿主内部管理。

这属于**逻辑卸载**。当前 DDM 没有 library unload，因此不能承诺回收已经加入 VM 的代码、类型元数据或模块 static 字段。为支持同一进程再次打开，`LoadedModuleTable` 仍需保留最小的 App 创建函数与产物身份记录，不能长期保留已结束的 App、scope 或捕获它们的页面/组件 builder；真正的 VM 级卸载只能发生在宿主进程退出后。

当前 `.fma` 整包缓存到磁盘，运行准备时解出所需 bytecode 和资源 bytes；运行结束后释放框架持有的资源引用，已加载创建函数继续保留。磁盘展开安装和按需读取属于后续优化，不是本轮迁移要求；业务自行保存的 bytes 或 static 引用仍不能被强制清除。

## 11. 版本更新与回退

本节保留完整框架的版本治理方向。当前 SDK 已实现运行版本锁定、健康版本晋升、离线缓存与失败回退；没有公开 UpdateManager/applyUpdate，也不通过更新隐式 reLaunch。下面的更新检查事件、pending 状态持久化和主动重启 API 属于后续设计，不是本轮 CLI/服务端拆分要求。

DDM 的新增语义非常适合“加载不同小程序版本”，但不适合原地覆盖已有 Dart library。解决方式如下。

版本选择由底层 `Release Resolver` 自动完成，不暴露给最终用户手动选择版本。为了对齐微信、支付宝、抖音等 UpdateManager 的公开语义，需要区分四个状态：

```text
latestRelease   # 更新检查返回的、当前设备有资格获得的最新版本
pendingRelease  # 已下载并校验完成，等待应用；对应 updateReady
currentRelease  # 本机当前默认启动、最后已知健康的版本
sessionRelease  # 当前 session 实际运行的不可变版本快照
```

底层还可以保留历史 `fallbackRelease` 和 `quarantinedRelease` 集合，但它们不属于小程序开发者可见的更新 interface。开发 demo 中的 Publish/Rollback 按钮只是验收工具，不属于产品 interface。

对应公开更新语义：

- `latestRelease != currentRelease`：等价于 `onCheckForUpdate(hasUpdate: true)`；
- latest 下载、验签和安装成功：写入 `pendingRelease`，等价于 `onUpdateReady`；
- 下次冷启动自动应用，或小程序通过 `applyUpdate()` 请求宿主重启后应用；
- 下载或校验失败：等价于 `onUpdateFailed`，`currentRelease` 不变；
- 已运行 session 永远继续使用自己的 `sessionRelease`，不能热切换实现。

### 11.1 每个版本使用唯一 library URI

```text
miniapp/<appId>/<version>/<buildId>/...
```

该格式与构建工具和 manifest 示例一致；`runtimeId` 另用于兼容性和缓存身份。相同产物在一个进程中只加载一次。新版本使用新前缀，所以它添加的是一组新的 library；新的 session 再调用该版本的 `MiniAppFactory` 创建自己的 App。

### 11.2 会话版本快照

一个 `MiniAppSession` 从 App 创建到宿主结束这次运行，始终绑定同一个版本：

- 后台发现新版本时，只下载和安装，不改变现有 session。
- 下一次新 session 才选择新版本。
- 已经打开的页面和页面间跳转继续使用原 App 与原版本。本期不定义业务清栈；未来主动应用更新须通过明确的运行重启语义建立新版本 App，不能通过普通 push 偷换版本。
- 已挂载的共享组件同样锁定提供方版本；提供方的后台更新或另一个 session 切版不能替换它们。如何把提供方更新应用到仍存活的使用方，需与组件实例策略一起确定，不能强行重启所有使用者。
- 这样不会出现旧页面调用新代码、旧状态传给新类型的混合运行。

### 11.3 回退

正常更新和失败回退都由底层状态机控制：

1. 后台检查得到 `latestRelease` 后只下载、校验和安装为 pending，不在后台调用 DDM loader；
2. 下一次冷启动，或 `applyUpdate()` 触发的重启中，尝试从 pending 创建新 session；已有 session 继续使用自己的 `sessionRelease`；
3. 可捕获且确认属于包/运行故障的入口类型、App 创建、初始化或首次 UI 健康检查失败时，将 pending 标记为 quarantined，`currentRelease` 保持不变；未知 route、未知组件或非法 args 属于请求错误，不据此隔离整个版本；
4. 同一次打开自动重新使用 `currentRelease`；若 current 本身损坏，再尝试历史 `fallbackRelease`；
5. pending 通过健康门槛后，原子更新 `currentRelease` 并清除 pending，旧 current 进入 fallback 历史；
6. 控制面回退表现为发布一个更早但仍合法的 latest，设备侧仍按 `latest → pending → current` 状态机收敛。

仅使用共享组件时，健康检查同样等待其首次实际可见帧；页面还需通过 `pageReady`。创建函数存在或下载完成都不能代替该门槛。VM / 进程崩溃不保证能在同一次调用内回退；恢复要依赖宿主重启后的持久化状态。

由于当前没有 unload，频繁在一个进程内加载很多版本会积累代码和元数据。后续可研究每个进程的版本加载预算；当前 SDK 没有定义该阈值，不将它追加到本轮迁移。

## 12. 生命周期

宿主用页面和共享组件包装器把 Flutter/Router 事件转换成稳定的小程序事件；组件关联的 App 显隐按有效展示面聚合，字段、pageId 和结束顺序见 [SDK 契约第 3 节](mini-app-sdk-contract-draft.md#3-生命周期事件)：

| 小程序事件 | 触发点 |
| --- | --- |
| `appLaunch` | 创建 `MiniApp` 后、处理首个页面或共享组件前触发一次；宿主等待回调完成后再解析 UI |
| `appShow` | App 的页面或组件开始可见，或有效使用方回到前台；聚合规则不能靠普通 `build` 推断 |
| `appHide` | App 没有可见 UI 消费者，或宿主进入后台；不等同于关闭 |
| `pageLoad` | 路由参数解析完成、首次构建前 |
| `pageShow` | Route 成为顶部可见页 |
| `pageReady` | 首帧结束后的 post-frame callback |
| `pageHide` | 被其他 Route 覆盖或 App 后台 |
| `pageUnload` | Route dispose |
| `appClose` | 宿主明确结束这次运行，页面/组件与准备操作均已释放，调用 `MiniApp.close()` 之前；只触发一次 |

生命周期由宿主发出，不能让每个动态页面或共享组件自行推断 Navigator 和 App 状态。公开事件包含 `type/pageId/route/args`，应用身份从 App 持有的 scope 获取，不在事件中重复；内部诊断日志可附带 `appId/version/sessionId` 和组件实例标识。不能为无页面的 App 伪造页面事件。组件使用 Widget 自身的挂载/更新/卸载回调，不接收页面事件。应用回调在单次运行内串行，`close()` 由宿主至多调用一次，失败时也必须完成宿主侧清理。

关闭 session 时，宿主必须调用 `MiniApp.close()`，释放 App、callbacks、页面与组件引用和 capability objects。它可以丢弃会话业务对象的引用，却不能卸载已经加入 VM 的 library；动态代码自己保存在 static 字段里的引用也无法由宿主强制清理。

## 13. 动态资源

下载后的资源不属于 Flutter 编译期 `rootBundle`。模块不应直接使用普通 `AssetImage` 假设文件已经进入 App bundle，而应通过宿主资源 interface：

```dart
pageContext.scope.assets.bytes('images/logo.webp');
```

当前构建工具把声明资源写入 `.fma` 的 `assets/<逻辑名称>`，SDK 验证后通过只读 bytes 提供访问。整包保存在磁盘，运行期间关联资源 scope；scope 关闭后拒绝读取，框架释放其引用。共享组件使用提供方 App 的 scope，不根据使用方的 Flutter `BuildContext` 猜测包身份。

当前没有 `MiniAppImage.asset`、Flutter AssetBundle 集成、磁盘资源目录或字体加载 API。这些可作为后续适配方向，不是当前 SDK 的已实现接口或本轮迁移要求。

## 14. 主包与分包策略

### 14.1 第一版：一个小程序版本一个 bytecode

优点：

- 单个 App 内没有代码分包依赖解析；跨 App 共享组件的提供方仍由宿主单独准备；
- 公共业务代码只编译一次；
- 一个 App 的页面和共享组件实现都在已加载的主 bytecode 中，由两类工厂解析；
- 更新和回退的原子单位清晰。

代价是首次进入任意页面都要下载整个代码模块。对 MVP，这比一开始复刻微信分包语义更稳妥。

### 14.2 第二版：独立路由模块

如果 bytecode 体积证明需要分包，需要另行确定“页面或组件出口 → 延迟代码模块”的定位协议。2026-09-08 的四方法协议不提供这份索引，不能沿用已经删除的 `MiniAppConfig.routes`，也不能靠同步 factory 自动完成异步下载。

宿主必须在下载目标模块之前知道 package/module id，这份定位信息不能只存在于尚未加载的目标 bytecode 中。后续可以研究主包中的异步解析能力，或签名 release snapshot 中的分发定位信息；目前不选定具体方式，也不把页面实现或生命周期搬入 manifest。

每个模块必须：

- 有独立且唯一的 library URI 前缀；
- 只依赖宿主 `mini_app_sdk`，不直接 import 另一个动态模块；
- 自己携带其业务依赖；
- 只实现分配给自己的页面或组件，按待定义的分包 interface 提供给宿主。

一个小程序运行中的多个代码模块共享该次运行的 App。`MiniAppFactory` 属于应用主入口；不能因为加载一个分包就创建另一个 App。分包的具体 UI 接入 interface 留到实现分包时确定。它与请求另一个小程序提供共享组件是两种不同关系。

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
appInitializationFailed
routeNotFound
componentNotFound
invalidArguments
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
app.create.end
page.firstFrame
component.request
component.mount/unmount
app.close
```

关键维度包括 `appId/version/runtimeId/packageHash/path/cacheHit`；共享组件还记录 provider/consumer session 和挂载实例标识。模块加载或入口类型校验失败后，要区分“包尚未进入 VM，可安全重试”和“library 已加入进程但创建入口无效，只能换版本或等宿主进程重启”的情况。普通请求错误不能触发同一 bytecode 的重新加载。

## 16. 测试 seam

本节及 [SDK 契约第 8 节](mini-app-sdk-contract-draft.md#8-验收要求只写要求不写测试)记录 SDK 的验收要求；当前测试入口见第 20 节。本期仍不加入 reLaunch/业务清栈能力；构建工具与独立服务端测试通过各自公开入口验证共享协议。

`MiniAppManager` 的 interface 同时是主要测试面。其内部需要这些可替换 adapters：

- HTTP Release Catalog / in-memory catalog；
- HTTP Artifact Transport / local-memory transport；
- 文件 Package Store / 临时或内存 store；
- 真实 DDM Runtime Adapter / fake runtime adapter。

普通单元测试通过 fake DDM adapter 返回预制 `MiniAppFactory`，验证完整的下载、校验、App/session、带参数路由、组件和版本状态机。只有少量集成测试需要真实 DDM Engine。

必须覆盖的行为：

- 两次并发打开同一路由只下载、加载一次；
- 缓存包离线可打开；
- 签名、hash 或 `runtimeId` 不匹配时不进入 DDM loader；
- bytecode 返回错误类型时不发布可调用创建入口；App 创建/初始化失败时不发布活动 session；
- 新版本下载完成后，旧 session 继续运行旧版本；
- 新 session 使用新版本；
- 回退后新 session 使用上一稳定版本；
- 同一版本不会在同一进程重复调用 `loadModuleFromBytes`；
- 同一创建函数创建的不同 App 不共享会话业务状态；恢复和内部导航不重新创建 App；
- App 关闭后重新打开会创建新 App，并复用已加载的创建函数；
- 页面/组件收到本次 args；同 route 不同 args 不复用错误 builder；组件参数更新不重复增加挂载引用；
- 未知 route/组件与非法参数正确失败，不污染版本选择、加载缓存或其他消费者；
- 仅使用共享组件时创建提供方 App，但不打开其首页或虚构页面生命周期；
- 同一共享组件两次挂载分别持有引用；卸载其中一个不影响另一个；失败和取消不泄漏引用；
- 提供方无页面但仍有共享组件或准备操作时，不关闭 App 或失效资源；
- 组件使用提供方的锁定版本资源，使用方更新或另一提供方 session 更新不串用资源；
- 页面和共享组件通过 Flutter `BuildContext` 查到自己的导航绑定，不需要 `MiniPageContext.navigator`；多个 App 同时存在时不串用全局“当前 App”；
- A 的组件嵌入 B，且双方存在同名路由时，组件省略 appId 的 push 只解析 A 的页面，并沿用组件所属 A 会话的锁定版本；B 页面自身的默认导航仍属于 B；
- 组件显式传入 B 的 appId 时，请求目标为 B，不改写组件原有的 A 绑定；具体运行选择和页面行为按 SDK 契约 B1 验收；
- A 不存在目标路由但 B 存在同名路由时，组件省略 appId 的请求按 routeNotFound 失败，不回退到 B；
- 没有导航绑定、绑定已卸载或异步加载完成前调用方已退出时，明确失败或取消，不误操作另一个页面栈；
- 生命周期回调串行且 `close()` 至多一次；业务回调抛错也完成宿主引用清理；
- 多次加载不同版本后记录内存增长。

### 16.1 Navigator 结果契约的迁移验收

以下为此前 SDK 迁移保留的结果契约验收要求。从 Navigator 的公开 interface 发起调用，通过受控准备任务和实际路由挂载验证：

- 缓存命中和首次下载两条路径中，页面显示后结果 Future 仍未完成；目标页 `pop<T>(result)` 返回对应值，无结果返回得到 null。
- 用户从 splash 返回得到 null；晚到的下载 / 加载完成不会 push 页面，也不会重复完成 Future。
- 最终准备失败得到 Future error 而非 null；保留同一次打开的原地重试不提前结束 Future，重试成功后仍能取得目标页结果。
- splash 替换为业务页不会提前完成 Future；失败、取消和返回的交错只完成本次请求一次。
- 第一个页面的结果 Future 未完成时，仍可 push 第二个页面；第二个页面返回不完成第一个页面的 Future。
- 多个请求共享包准备时，各自页面结果及取消互不混淆，操作结束后正确释放各自引用。

### 16.2 SDK 封装与示例宿主的迁移验收

- 最小宿主通过 SDK 的创建/安装入口和公开导航打开小程序，不复制 Gate、不实现 Navigator/DDM adapter，不手动管理 session 生命周期或资源引用。
- SDK 提供默认 catalog、缓存、包管理和 loader 装配，宿主仅提供配置或必要的替换 adapter。
- 通用代码不反向依赖 demo 的 example_a/example_b 标识、发布/回退控制面、smoke 回调或私有 Widget State；验证通过 SDK interface 与 UI 行为进行，不为测试导出内部实现。
- SDK 与运行实现不存在反向依赖环；包协议及 CLI 构建工具不因接入 Flutter 宿主而失去纯 Dart 使用方式。

对应 [SDK 契约 H1/H2](mini-app-sdk-contract-draft.md#8-验收要求只写要求不写测试)。服务拆分继续保留 SDK 接入与真实 DDM 验收。

## 17. MVP 纵向切片

不要先实现管理后台、增量包或复杂分包。第一个完整切片只做：

1. Example A（`example_a`）小程序，包含 `/home` 和 `/detail` 两个动态 Flutter 页面。
2. Builder 生成一个含 bytecode、manifest、签名和图片的 `.fma`。
3. 本地 HTTP server 同时提供 release metadata 和 `.fma`。
4. 宿主执行 `MiniAppNavigator.of(context).push('/home', appId: 'example_a')`，首次下载并展示页面。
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

## 19. 本轮调整与后续范围

1. 此前 SDK 协议和公共实现下沉已完成确认与迁移，不重复开启 B1/B2/B3。
2. CLI 只保留 `build`，`list`、`serve` 已移除；服务入口、实现与测试位于 `pkgs/mini_app_server/`，host API 版本由工具依据公共协议自动写入。
3. 共享包与发布元数据协议归 `pkgs/mini_app_protocol/`；CLI、服务端分别使用，保持 SDK 与示例现有行为。
4. 按公开入口验证构建与服务协议，保留 Manager、Navigator、共享组件以及真实 DDM 在线/离线验收。
5. 上传、生产后台、Build Kit、主动更新和复杂分包后续分别设计，不在此次迁移中加入。

最先需要稳定的是**包协议和宿主 SDK interface**。下载算法、CDN、缓存淘汰甚至 DDM loader API 后续都可以通过内部 adapter 替换；一旦大量小程序依赖了不合适的宿主 interface，修正成本会高得多。

## 20. MVP 实现状态

本仓库已经按第 17 节完成 iOS Simulator 纵向切片，入口见
[宿主示例 README](../../examples/mini_app_host/README.md)。一条命令可以执行全部验收：

```bash
./examples/mini_app_host/tool/test_mini_app_mvp.sh
```

当前实现包括：

- `mini_app_protocol`：canonical manifest、逐 payload SHA-256、开发签名、ZIP `.fma` Builder 与带解压上限的 Verifier；
- `mini_app_sdk`：`MiniAppFactory` 创建入口、MiniApp 四方法、带 args 的页面和组件工厂、仅含 scope 的 Context、`MiniAppNavigator.of`、页面结果 Future 和启动 UI；运行管理、HTTP catalog/transport、原子缓存、single-flight、资源与生命周期实现均在 SDK 内部；
- 版本锁定与晋升：已有 App 保持自己的运行版本；候选包通过校验、加载、App 初始化及首次可见帧后晋升，页面还需通过 `pageReady`；加载完成本身不是健康门槛；
- Example A v1/v2：两个真实动态 Flutter 页面模块，各自使用唯一 library URI prefix，并把公共页面实现复用为源码依赖、分别编入各自 bytecode；
- loopback repository：由独立 `pkgs/mini_app_server/` 提供包下载、活动版本切换和回退，版本发布状态仍只保存在服务内存中；
- Flutter 宿主：只保留接入配置、示例 UI 和验收编排；通过 SDK 打开动态页面和挂载组件，不复制导航、加载或资源管理实现；
- 构建链：通过 `--host`、重复的 `--module` 指定工程，读取 pubspec 的 `flutter_mini_app` 配置并自动执行 `pub get`；`runtimeId` 是 Engine、Dart、platform dill、host dill、dynamic interface、编译器与编译配置共同形成的 SHA-256 兼容性指纹；构建不选择发布版本；
- 宿主接口：小程序只开放 SDK 业务入口、Dart 基础库和示例业务 UI 包 `package:mini_app_material/mini_app_material.dart` 中精确 `show` 白名单的 Material 导出；宿主继续维护 dynamic interface 配置。

以上描述当前 SDK、构建工具与独立服务端的职责。服务拆分沿用既有 HTTP 接口和发布行为，开发 active/rollback 仍是服务端发布的测试夹具，长期版本治理方向见第 11 节。`MiniAppModuleManifest` 继续表示代码模块产物，不因移除公共 Definition 而改名。

真实 DDM Simulator 验收已经证明：新进程首次通过 HTTP 下载并实际挂载 v1 Widget；动态 `/home` 通过 `MiniAppNavigator` push `/detail`，动态详情页再 pop；同一进程随后加载 v2 时，旧 v1 session 仍能完成自己的真实详情页往返；回退后新 session 重新使用 v1；停止 server 并重启 App 后，可从磁盘缓存恢复 release 和 `.fma`、挂载页面并再次完成路由往返。验收同时检查 Example A bytecode 和 `.fma` 没有被打入 Runner.app。

当前页面和组件工厂均返回 Flutter Widget。`DevHmacManifestSigner` 同时实现彼此分离的构建端 `ManifestSigner` 与宿主端 `ManifestVerifier`，仅演示开发签名协议；生产宿主的非对称验签属于后续工作，不纳入此次服务拆分。
