# MiniApp SDK 契约草案与验收要求

> 整理日期：2026-09-16；状态核对：2026-10-28。本文保留 SDK 设计与验收记录，所列 B1/B2/B3 已确认并完成 SDK 迁移，不再作为待确认分组。
>
> 现行接入与实现范围以 [MiniApp SDK README](../../pkgs/mini_app_sdk/README.md) 为准；当前 CLI 与服务端迁移的已确认目标和范围以 [mini_app_tool README](../../pkgs/mini_app_tool/README.md) 为准。下面保留的“草案”“建议”和迁移前类名用于记录设计过程，不表示 SDK 尚未实现。
>
> 工具与服务端已按确认方案调整：CLI 只提供构建，服务入口、实现与测试位于 `pkgs/mini_app_server/`，host API 版本由公共协议定义并由工具自动写入。本文保留 SDK 契约记录，不扩展 SDK 公共接口。
>
> 本文集中定义本期公开 interface，替代散落的“参数以后再定”。架构背景见[框架设计](flutter-ddm-mini-app-framework-design.md)，行业依据见[导航调研](mini-app-navigator-industry-contracts.md)及[运行复用与生命周期](mini-app-runtime-reuse-lifecycle-alignment.md)。本文没有重新调查 DDM 能力。

## 1. 范围与确认状态

### 1.1 已确认的约束

- `MiniApp` 保留 pageFactory、componentFactory、onLifecycle、close 四个方法；不恢复 MiniAppDefinition、MiniAppConfig 或独立 routes 表。
- 页面与共享组件的 factory 都接收 route / args，返回的 builder 都接收 MiniPageContext；该 context 只提供所属 App 的 scope。
- 导航使用 `MiniAppNavigator.of(BuildContext)`，不放进 MiniPageContext，也不让业务自行创建 Navigator。
- 单一 `push<T>(route, {appId, args})`：省略 appId 使用已绑定会话，非空 appId 进入显式目标应用的解析流程。
- `push<T>` 等待页面返回；最终准备失败走 Future error；splash 返回取消得到 null；原地重试不更换结果 Future。
- 共享组件默认绑定提供方 App，不因嵌入使用方页面而改变默认路由、资源和业务状态归属。
- 包准备与启动 UI 对业务封装，宿主定制名称为 splashWidgetBuilder。
- [mini_app_mvp_app.dart](../../examples/mini_app_host/lib/mini_app_mvp_app.dart) 中通用的宿主接入、DDM 加载、页面准备/导航和运行清理实现已下沉到 SDK 内部；demo 只保留宿主配置、演示 UI 与测试编排，不要求接入者复制这些实现。迁移职责记录见第 5.3 节。
- 当前不考虑 reLaunch 的语义或 API，包括“显式跨 App 打开时自动清空目标旧页面栈”。启动 splash 转为目标内容不是业务 reLaunch，仍在范围内。
- 先完成设计对齐，再写实现或测试代码。

### 1.2 沿用的行业对齐基线

按照上一轮要求，以现有行业调研的默认映射继续收敛：存活的独立 App 运行可以热恢复；组件运行参考插件的使用方作用域；隐藏不等于销毁；组件无权直接 pop 使用方页面；导航有序提交，准备可以共享。这些方向不重新作为开放选项讨论，具体 Dart 映射由本文补齐。

以下记录已确认的 SDK 定义与行为。第 9 节保留当时的确认分组，不重新开放已经确认的参数与映射。

### 1.3 本稿的覆盖边界

按用户要求排除 reLaunch/reset/业务清栈。本稿也未扩展 replace、Tab、无 UI context 的业务导航、路由分包定位，以及新的 http/storage/UpdateManager 公共 interface；这些是已确认 SDK 的覆盖边界，不表示永久排除后续能力。显式应用更新与重启的长期方向仍保留在架构文档，但不通过本期 push 隐式实现；现有版本锁定、包校验、离线缓存与回退验收仍保留。

## 2. 包内 App 与页面/组件协议

下列代码记录公开类型的设计，当前 SDK 已提供对应协议。Flutter 的 Widget、BuildContext、Key、WidgetBuilder 等类型采用 Flutter 定义；不在 SDK 中重新声明替代类型。

```dart
import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/widgets.dart';

typedef MiniAppFactory = MiniApp Function(MiniAppScope scope);
typedef MiniPageFactory = Widget Function(MiniPageContext context);
typedef MiniPageSharedComponentFactory = Widget Function(
  MiniPageContext context,
);

abstract interface class MiniApp {
  MiniPageFactory pageFactory(String route, {Object? args});

  FutureOr<void> onLifecycle(MiniAppLifecycleEvent event);

  FutureOr<void> close();

  MiniPageSharedComponentFactory componentFactory(
    String route, {
    Object? args,
  });
}

abstract interface class MiniPageContext {
  MiniAppScope get scope;
}

abstract interface class MiniAppScope {
  String get appId;
  String get version;
  String get sessionId;
  String get packageHash;
  MiniAppAssets get assets;
}

abstract interface class MiniAppAssets {
  Uint8List bytes(String path);
}
```

具体约束：

- scope 由宿主创建，不由包内 App 申报身份或版本；四个字符串在本次运行内不变。buildId、runtimeId 和安装路径由宿主产物记录管理，不为它们增加另一份业务配置对象。
- 页面与组件命名空间独立；两个 factory 解析各自出口、检查参数并返回 builder。未知出口分别报 routeNotFound / componentNotFound，参数错误报 invalidArguments，不隔离整个合法版本。
- args 由 factory 捕获，不再次塞进 MiniPageContext。调用方在请求与使用期间不得改变已传数据的含义；框架不承诺任意 Object 的深拷贝或跨私有类型序列化。
- 资源路径相对于提供方包的 assets 根目录；禁止绝对文件路径和目录穿越。缺失资源报 assetNotFound。
- 本期保留同步 bytes 读取：运行准备阶段使本期资源可同步访问；返回的字节视图只读。正常 close 完成后再次通过旧 assets 读取报 scopeClosed。已经被业务保存的字节引用不能被框架强行清除。
- 资源缓存按运行/有效消费者管理，不能因保留创建函数就永久保留全部解压资源。只有没有其他使用者时才能释放底层资源引用；代码 library 的保留与资源缓存释放分开。

DDM 入口继续返回创建函数，而不是业务 App 单例：

```dart
@pragma('dyn-module:entry-point')
Object? dynamicModuleEntrypoint() => createApp;

MiniApp createApp(MiniAppScope scope) => ShopApp(scope);
```

这里的 ShopApp 由业务实现，不是本期增加的 SDK 类型。同一不可变产物只取得一次创建函数；热恢复复用存活 App，正常回收后的新运行再次调用该函数，不重新装载同一 bytecode。

## 3. 生命周期事件

为避免“同一路由的两个页面”无法区分，页面事件带 pageId；不把 route 当作页面实例标识。App 已持有 scope，事件不再重复 appId/version/sessionId。以下字段与命名已随 SDK 协议确认。

```dart
enum MiniAppLifecycleType {
  appLaunch,
  appShow,
  appHide,
  appClose,
  pageLoad,
  pageShow,
  pageReady,
  pageHide,
  pageUnload,
}

final class MiniAppLifecycleEvent {
  const MiniAppLifecycleEvent.app(this.type)
    : assert(
        type == MiniAppLifecycleType.appLaunch ||
        type == MiniAppLifecycleType.appShow ||
        type == MiniAppLifecycleType.appHide ||
        type == MiniAppLifecycleType.appClose,
      ),
      pageId = null,
      route = null,
      args = null;

  const MiniAppLifecycleEvent.page({
    required this.type,
    required String pageId,
    required String route,
    this.args,
  }) : assert(
         type == MiniAppLifecycleType.pageLoad ||
         type == MiniAppLifecycleType.pageShow ||
         type == MiniAppLifecycleType.pageReady ||
         type == MiniAppLifecycleType.pageHide ||
         type == MiniAppLifecycleType.pageUnload,
       ),
       pageId = pageId,
       route = route;

  final MiniAppLifecycleType type;
  final String? pageId;
  final String? route;
  final Object? args;
}
```

事件只由框架调用 onLifecycle 发出。构造器的 assert 便于开发期检查，宿主仍须保证 release 路径中事件种类和字段合法，不把 assert 当安全验证。

| 事件 | 确切含义 |
| --- | --- |
| appLaunch | 创建 App 后一次；等待完成后才解析首个页面或组件 |
| appShow / appHide | 本次运行有/没有有效展示面，结合宿主前后台聚合；不是创建和销毁 |
| pageLoad | factory 已成功解析、首次构建前；同一 pageId 一次 |
| pageShow / pageHide | 该页面成为有效展示面或被覆盖/宿主后台 |
| pageReady | 该页面首次有效渲染帧结束；提前取消不补发 ready |
| pageUnload | 页面实际卸载；不因其他页面覆盖而触发 |
| appClose | 宿主正常结束运行时一次，随后调用 close |

同一运行内串行分发生命周期。正常清理顺序为页面/组件/请求结束、必要的 appHide、appClose、close、scope 失效与宿主引用释放；回调抛错也必须继续宿主清理。appClose 是结束通知，close 是业务清理，两者不应各自重复执行同一清理动作。进程强制终止不保证收到任何结束回调。

仅使用组件的 App 不产生虚构的页面事件。多个组件按有效承载面的显隐聚合：从零到有时 show，从有到零时 hide；第二个组件挂载不再次 launch/show。隐藏但仍挂载的组件保留资源引用；只剩准备任务并不算已有展示面。以路由提交后的状态聚合，避免瞬间挂载变动产生假的结束/重启。

## 4. 导航契约

### 4.1 公开签名

实例方法保持已确认的形式：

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

该类型还提供静态取得入口，公开签名为 `static MiniAppNavigator of(BuildContext context)`。这里只声明其签名，不放入缺少方法体的 Dart 类代码中；具体查询与绑定安装由 SDK 内部实现。

- of 查找最近的框架绑定。无绑定时报 navigatorUnavailable；卸载后保存的旧句柄不再可用。不提供静默回退到宿主根 Navigator 的行为。
- push 的可捕获校验与准备失败统一通过返回的 Future 报错；of 和 void pop 的非法调用通过同步 MiniAppException 报错。
- route 必须显式提供，使用以 `/` 开头、不含 query/fragment 或目录穿越的包内页面路径。`/` 可以是 App 自己实现的普通路由，不自动视为默认首页。
- appId 的空字符串为 invalidArguments，不等于 null。appId 大小写/合法身份由 catalog 与签名身份校验，不自行改写目标身份。
- 提交后等待目标页返回 result；取消准备得到 null；最终准备错误得到 Future error；每次请求只结束一次。仅覆盖、隐藏或 App 保活不完成结果。

### 4.2 B1：本期页面行为与显式 appId 的默认草案

为了落实“暂不考虑 reLaunch 语义”，建议本期让每次有效 push 创建新的 Page，并按宿主导航域的 LIFO 顺序返回；可以复用 App，但不复用旧 Page 来冒充本次 push，也不自动清空旧栈。

例：`A/home → B/home → A/detail` 的最后一步复用可恢复的独立 A 运行，但创建新的 A/detail 页面；其返回回到 B/home，不关闭原来的 A/home。这是本期 Flutter 页面映射建议，不是声称微信跨 App 的界面栈完全如此。

| 发起位置和参数 | 本稿建议选择的运行 |
| --- | --- |
| 普通 A 页面，未传 appId | 已绑定的 A session |
| 普通 A 页面，显式 appId 为 A | 显式解析后复用可恢复的独立 A session；不触发清栈 |
| A 组件嵌 B 页面，未传 appId | 该组件在 B 的消费作用域内使用的 A session |
| A 组件嵌 B 页面，显式 appId 为 A | A 的独立运行，不自动借用组件提供方 session |
| A 组件嵌 B 页面，显式 appId 为 B | B 的独立运行；不改变组件自己的 A 绑定 |
| 未绑定 App 的宿主入口 | 必须显式给出 appId，再解析其独立运行 |

appId 是身份，不是 sessionId。只有命中同一个可恢复运行范围时才复用；不同用户/宿主运行域不共享会话。组件版 A 与独立 A 可以拥有各自的业务状态和锁定版本，这不改变对不可变代码产物的加载去重。

### 4.3 B2：根页 pop 的默认草案

建议统一由 MiniAppNavigator 将当前可操作的 mini-app 页面返回：内部页面 pop 后显示上一页；该 App 的最后一个可操作页面返回到来源小程序页面或宿主页面。没有可返回目标时以 navigationDenied 拒绝，而不是退出宿主进程。

这只是统一 Dart 入口对应用边界的适配，不把厂商“页面返回”和“退出小程序”说成同一个 API。页面返回的 Future 正常完成；App 可以留在空闲缓存中，并不因此马上 close。

权限按实际会话与导航域检查：A 的绑定只能返回所属 A 运行的可操作顶层页面，不能仅因挂在 B 页面中就 pop B；同 appId 的另一个 session 也不是同一主体。需要关闭 B 时由 B 处理组件事件。系统返回和宿主导航动作由宿主管理，不能让组件持有无限制的 NavigatorState。

### 4.4 有序提交与取消

沿用行业对齐草案：同一导航域内按接收顺序提交有效请求，不根据下载完成速度抢跑；独立导航域互不阻塞。前一请求完成提交、最终失败或取消后推进下一请求，不等待前一个页面的结果 Future。

包准备可 single-flight，每次 push 的结果和取消独立。来源在提交前卸载时取消对应请求并返回 null，禁止晚到 push；已经卸载后再主动使用旧句柄则报 sourceDisposed。后一次 push 不隐式取消前一次，不按 route/args 合并页面结果。

## 5. 宿主接入与 splashWidgetBuilder 草案

### 5.1 宿主 Widget

MiniAppHost 由 SDK 的宿主接入入口提供，实现位于 SDK 内部，而非要求业务 MiniApp 实现第五个方法，也不是留给示例宿主自行实现的 Widget。以下记录构造签名，实际接入见 SDK README：

```dart
MiniAppHost({
  Key? key,
  required MiniAppManager manager,
  required GlobalKey<NavigatorState> navigatorKey,
  required Widget child,
  MiniAppSplashWidgetBuilder? splashWidgetBuilder,
});
```

manager 是宿主拥有、通过 SDK 宿主入口取得的运行时对象，不下发给包内业务，也不以 MiniAppConfig 包装它。默认 catalog、包管理、缓存与 DDM adapter 的组合由 SDK 内部完成；宿主提供发布源、runtimeId、缓存位置和验签配置等输入，只在确有差异时注入替换 adapter，不再照抄 demo 的构造链。

上面的 manager 参数表达运行时绑定与所有权，不意味着普通接入者必须自行组装内部实现。SDK 已提供 `MiniAppManager.http` 便捷创建入口，参数与接入示例见 SDK README。对于调用者提供的 manager，MiniAppHost 不创建另一份，也不拥有其销毁权限；移除 Host 只取消它拥有的请求与挂载。宿主结束整个运行时时再统一释放 manager。

同一个 navigatorKey 表示一个宿主导航域。Host 只追踪并管理自己创建的 mini-app 页面，不擅自清理宿主其他路由；系统返回及宿主移除托管路由必须被接入层观察到并完成对应资源释放。重复为同一 key 安装不相容 Host 应显式失败。

使用位置示意：

```dart
MaterialApp(
  navigatorKey: navigatorKey,
  builder: (context, child) => MiniAppHost(
    manager: manager,
    navigatorKey: navigatorKey,
    child: child!,
  ),
  home: const HostHome(),
);
```

manager、navigatorKey 和 HostHome 是宿主已有对象/Widget，不是新增的业务 SDK 类型。HostHome 后代可以通过 of(context).push('/home', appId: 'shop') 首次打开；不另加一套宿主 open API。上面示例仅说明安装位置，不代表已接入 Flutter Router API 的所有变体。

### 5.2 启动 UI 的完整输入

```dart
typedef MiniAppSplashWidgetBuilder = Widget Function(
  BuildContext context,
  MiniAppSplashContext splash,
);

enum MiniAppPreparationStage {
  resolving,
  downloading,
  verifying,
  installing,
  loading,
  creating,
  resolvingPage,
  awaitingRetry,
}

abstract interface class MiniAppSplashContext {
  String get appId;
  String get route;
  MiniAppPreparationStage get stage;
  double? get downloadProgress;
  MiniAppException? get error;
  VoidCallback? get retry;
  VoidCallback get cancel;
}
```

downloadProgress 只描述当前下载的 0–1 进度；总大小未知、阶段无进度或未下载时为 null，不伪造整个启动过程的百分比。当前传输接口返回完整包，不提供字节进度，所以此字段为 null。没有展示 splash 的快速路径不因此增加等待帧。

builder 构造 UI，不启动任务；框架在状态变化时重建。error/retry 只在仍允许同一请求原地重试时提供，stage 为 awaitingRetry，原 Future 继续等待；retry 不能对已经可能进入 VM 的同一失败产物重复装载。最终失败不再提供有效 retry，清理启动占位并完成 Future error。

cancel 表示用户撤销仍在准备的打开，完成 null；UI 上的重试/取消由按钮回调调用。过期状态保存下来的回调必须成为无副作用操作，不能重启已终止请求。未提供自定义 builder 时，框架提供可返回、必要时可重试的默认启动 UI。

### 5.3 MVP 公共实现下沉 SDK：已确认的职责要求

本节保留迁移前 MVP 的职责划分，当前示例文件为 [mini_app_mvp_app.dart](../../examples/mini_app_host/lib/mini_app_mvp_app.dart)。“公共实现”指可供各宿主复用的框架实现，不是只迁移没有下划线的 Dart 类；表中的 Gate 和私有类名是迁移前位置，通用实现现已下沉。

| 迁移前位置 | SDK 内部负责 | demo 保留 |
| --- | --- | --- |
| `_MiniAppMvpAppState.initState` 中的运行时装配 | 标准 release catalog、包管理、文件缓存、验签和 DDM adapter 的组合与资源所有权 | 发布源、runtimeId、缓存目录等配置值；开发验签材料与 smoke 运行隔离参数 |
| `_FlutterDdmRuntime` | 调用 loader、转换加载故障、保留是否可能进入 VM 的判断；作为 SDK 内部 adapter | 不再实现 loader adapter，也不直接调用 loader |
| `_MiniAppGatePageState._load` 与通用 loading/error/retry 逻辑 | 请求准备、结果检查、取消/重试、页面挂载、过期结果清理及默认启动 UI | 可选 splashWidgetBuilder 的视觉定制，不管理准备任务 |
| `_FlutterMiniAppNavigator` 与入口手写的 `Navigator.push` | `of(context)` 绑定、目标解析、SDK 路由容器、push/pop 结果、权限与队列 | 调用 SDK 的 push/pop，不实现或 bind Navigator |
| Gate 中 session 的持有与 dispose 清理 | 页面/组件/操作引用、生命周期、运行保活与最终 close；不能沿用“每个页面 dispose 都结束 App” | 不操作 session.close 或资源引用计数 |
| Gate 中混入的 `hello` 标题、发布菜单、版本提示 | 仅可复用的页面承载和默认启动/错误 UI；不强制所有业务页套相同 demo Scaffold/AppBar | `hello` 专用展示、发布/回退按钮与主题 |
| `_DevelopmentReleaseController`、`_runSmokeCheck`、`_openMountedMiniApp`、`_MountedMiniApp` | 不提供 `_admin/hello/active`、smoke 专用回调或访问私有 State 的入口 | 开发控制面与集成测试编排；迁移时改用 SDK interface 和实际 UI 行为，不再依赖 Gate 的 GlobalKey/私有方法 |

这不是把 Gate 原样改成公开类：现有“每次打开都 push Gate”的路径要按第 4、5 节契约替换，准备、导航与页面结果由同一套 SDK 实现管理。共享组件也复用 SDK 的准备、App/scope 与引用管理，不能在 demo 新增第二套组件运行时。

SDK 的稳定业务入口只暴露 MiniApp、Context、Navigator 和组件消费等 interface；宿主入口暴露安装及必要配置。Gate、Navigator 的具体实现、DDM adapter、session 表、队列和引用计数放入内部目录，不作为普通接入 interface 导出；也不为 smoke 测试扩大业务 interface。

包依赖已随下沉收敛：宿主运行实现和适配器测试统一位于 SDK，测试通过 `mini_app_host.dart` 公开入口验证。SDK 依赖纯 Dart 的包协议与底层 loader，宿主不再直接依赖 loader。构建工具继续使用包协议，不能因 SDK 引入 Flutter 导致 CLI 被迫依赖 Flutter UI。具体目录布局见[框架设计第 4.2 节](flutter-ddm-mini-app-framework-design.md#42-建议的代码布局)。服务端在 `pkgs/mini_app_server/` 独立维护，与 CLI 通过公共协议对接。

Material 白名单属于业务 UI 定义，由 `examples/mini_app_material` 独立维护，导入 URI 为 `package:mini_app_material/mini_app_material.dart`，保留原有精确 `show` 范围。示例宿主的 dynamic interface 引用同一 library URI；新增宿主维护自己的 UI 开放策略。下载、缓存、导航、生命周期等公共基础能力由 `pkgs/` 中对应职责的 package 提供，接入方无需复制框架基础实现。`examples/` 保留业务代码、业务 UI 导出、接入配置及验收编排，根 `tool/` 保留仓库开发检查与工具链入口。

## 6. 共享组件的消费入口草案

提供方继续实现 componentFactory。使用方通过 SDK 的 MiniAppComponent Widget 挂载，不直接获得提供方 App 或自己管理 bytes、close 和引用计数。公开构造签名：

```dart
MiniAppComponent({
  Key? key,
  required String appId,
  required String route,
  Object? args,
  WidgetBuilder? loadingBuilder,
  MiniAppComponentErrorBuilder? errorBuilder,
});

typedef MiniAppComponentErrorBuilder = Widget Function(
  BuildContext context,
  MiniAppException error,
  VoidCallback? retry,
);
```

这里的 route 是组件出口，而不是页面 route。appId 必填，避免组件提供方随外层导航状态改变；同一 SDK 在宿主原生 Flutter 页中使用时，由 Host 的消费作用域管理。没有有效 MiniAppHost 时明确失败。

- 冷加载只显示组件位置的 loadingBuilder，不 push splash 页面、不打开提供方首页；缺省 loading/error UI 由框架提供。
- 提供方 Widget 必须位于框架注入的提供方导航绑定下方，资源 scope 也属于提供方。loading/error builder 则属于使用方 UI；它们的 context 不假装提供方 App 已就绪。
- 同一个使用方 session、同一个提供方不可变版本可以复用提供方 App；每个 Widget 挂载仍有独立状态和引用，不能共享同一个 Element/State。
- 每个使用方 session 在首次成功取得某提供方时锁定其版本；后续同提供方挂载沿用这个选择，不因后台更新产生半个使用方界面是 v1、半个是 v2。新使用方 session 才重新选版。该选择已随第 9 节的接口/生命周期组确认。
- args 更新时重新选择捕获本次参数的 builder；同一 key、相同 appId/route 不因此新增一次挂载引用。appId/route 或 key 改变时终止原请求/挂载并解析新目标；旧异步结果不能覆盖新组件。
- 卸载只释放自己的引用；仍有其他页面、组件或有效操作时不关闭提供方。可重试错误在当前挂载内重试；卸载后回调无效。
- 使用方结束不等于其所有曾使用的提供方立刻销毁：已从组件打开、仍有效的提供方页面继续持有自己的引用。嵌套跨 App 消费按实际调用会话归属；本期建议检测并拒绝跨 App 循环组件依赖，报 componentDependencyCycle，不用无限创建 session 绕过检测。

普通使用示意：

```dart
MiniAppComponent(
  appId: 'shop',
  route: '/product-card',
  args: const {'id': '42'},
);
```

## 7. 错误与外部 URI 适配草案

```dart
enum MiniAppErrorCode {
  invalidArguments,
  invalidRoute,
  navigatorUnavailable,
  sourceDisposed,
  navigationDenied,
  releaseNotFound,
  incompatibleRuntime,
  downloadFailed,
  integrityFailed,
  installFailed,
  bytecodeLoadFailed,
  invalidEntrypoint,
  appInitializationFailed,
  routeNotFound,
  componentNotFound,
  componentDependencyCycle,
  assetNotFound,
  scopeClosed,
  capabilityDenied,
}

final class MiniAppException implements Exception {
  const MiniAppException({
    required this.code,
    required this.message,
    this.cause,
  });

  final MiniAppErrorCode code;
  final String message;
  final Object? cause;

  @override
  String toString() => 'MiniAppException($code): $message';
}
```

错误类型统一，不把底层异常当作稳定的业务分支。cause 供诊断，不保证底层类型和文本稳定，也不直接呈现给最终用户。是否允许重试由运行时结合 VM 进入状态等判断，不单凭业务传入的错误 code 决定。

未知 route/组件、非法 args、权限或来源失效是请求错误，不触发版本隔离。包完整性、兼容性、入口与 App 初始化故障继续由宿主既有版本治理处理；最终不能恢复时再结束本次 Future。

外部 `miniapp://appId/path?query` 只在宿主入口转换成 appId / route / args；不要求业务自行拼 URI。建议普通 push 的 route 不同时携带 query；外部 query 转只读 `Map<String, String>` 作为 args，重复 query 键在本期明确拒绝，避免静默丢失值。若宿主还要合并额外 args，必须自行先完成转换，只向 push 提交一份 args，不新增第二个 query 参数。

## 8. 验收要求：只写要求，不写测试

以下通过公开 interface 验证；DDM、传输、时间与存储使用外部 adapters 控制。Manager 的宿主运行时接口继续承担运行管理，新增 UI 行为以 Navigator 和组件消费入口观察，不读取私有页面表或引用计数来证明正确。

| 编号 | 测试面 | 可观察的验收结果 |
| --- | --- | --- |
| M1 | Manager / App factory | 同一产物只加载一次；存活运行复用；回收后新建 App，但不重复加载同一 bytecode |
| M2 | Manager / scope | 热恢复版本不变；新 session 才重新选版；旧 scope 关闭后不能继续读取资源 |
| M3 | Manager / 包准备 | 缓存离线可用；完整性/兼容性不通过不执行入口；请求错误不隔离版本 |
| M4 | Manager / 生命周期 | appLaunch 与 close 各至多一次；仅使用组件没有 pageLoad；回调异常仍完成宿主清理 |
| N1 | Navigator | 冷/热两条路径目标页显示后 Future 仍等待；pop 返回对应 T 或 null；子页面返回不结束父页结果 |
| N2 | Navigator / splash | splash 转为目标内容不提前完成 Future；取消后晚到准备结果不打开页面；失败/取消竞态只结束一次 |
| N3 | Navigator / splash | 原地重试保持原 Future；最终失败得到 MiniAppException；过期 retry/cancel 没有副作用 |
| N4 | Navigator | 有效请求按序提交，缓存命中不抢跑；共享准备不合并结果；排队不等待页面关闭 |
| N5 | Navigator | A → B → A/detail 复用正确 App、创建新 Page，不重建/清空原栈；显式相同 appId 不混用组件会话 |
| N6 | Navigator | 根页正确返回来源或宿主；无目标时拒绝；组件不能 pop 使用方页面；系统返回正常释放页面 |
| C1 | MiniAppComponent | 冷加载只出现局部占位；组件成功后使用提供方 scope 与默认导航，不产生虚构页面 |
| C2 | MiniAppComponent | 两次挂载状态独立，可共享所属 App；卸载一个不关闭仍在使用的提供方 |
| C3 | MiniAppComponent | args 更新不串旧 builder、不新增挂载引用；目标更改/卸载后旧结果不会晚到覆盖 |
| C4 | MiniAppComponent | 使用方之间与独立提供方运行不混状态；按使用方锁定提供方版本；循环依赖受控失败 |
| C5 | Navigator + MiniAppComponent | 组件打开的提供方页面独立持有运行引用；来源组件卸载不会销毁仍在使用的页面/资源 |
| H1 | SDK 宿主接入 | 最小宿主通过 SDK 创建/安装入口和公开导航即可打开页面；不复制 Gate、不自行实现 Navigator/DDM adapter、不手动管理 session 引用；默认运行时装配来自 SDK |
| H2 | SDK interface 与依赖 | 通用实现不依赖 demo 的 hello、发布控制面、smoke 回调或私有 State；业务入口不导出宿主内部实现；不存在 SDK/runtime 反向依赖环，纯 Dart 构建工具仍可独立使用包协议 |
| I1 | 真实 DDM 集成 | 两版本创建函数、带结果的页面往返、资源读取和跨作用域组件实际挂载；保留离线与旧版本 session 验收 |

不新增 reLaunch/清栈的测试要求。splash 的内部过渡仍属于 N2，不因排除业务清栈语义而移除。

SDK 已采用 Widget / BuildContext 类型，替代早期纯 Dart SDK 返回 Object 的 MVP；Flutter 测试环境、动态接口可见性和 CLI 的纯 Dart 依赖分层已纳入迁移验证。此处记录验收要求，实际测试入口与实现范围见 SDK README；构建和服务测试见各自 package，不修改 Flutter/DDM 源码。

## 9. 设计确认清单与下一阶段门槛

下表保留当时的设计确认分组，三组均已确认并完成 SDK 迁移。第 5.3 节“公共实现下沉 SDK、demo 不承载框架实现”也已落实；这些不再是当前工具与服务端拆分的待确认项。

| 组 | 本稿给出的具体方案 | 状态 |
| --- | --- | --- |
| B1 | 无 reLaunch：每次 push 创建新 Page；复用 App 不复用旧 Page；显式 appId 按独立运行解析，与组件消费作用域分开 | 已确认并迁移，见第 4.2 节 |
| B2 | pop 统一返回可操作的 mini-app 页面，到根页委托宿主返回；无目标拒绝；不得越权 pop 使用方页面 | 已确认并迁移，见第 4.3 节 |
| B3 | 本稿覆盖边界、scope/事件/错误字段、SDK 宿主创建/安装参数与内部依赖布局、splash 参数与重试、组件消费入口及版本锁定、外部 URI 校验和验收要求 | 已确认并迁移，见第 1.3、2、3、4.1、4.4、5、6、7、8 节 |

CLI 命令职责、独立服务端 package、共享分发协议定义和 host API 版本自动写入已按确认方案实施，配置与命令见 [mini_app_tool README](../../pkgs/mini_app_tool/README.md)。上传、服务持久化和生产后台继续留待后续设计，不扩展本文 SDK 契约。
