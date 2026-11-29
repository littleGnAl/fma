# Flutter MiniApp

基于 Flutter DDM 的第一方 MiniApp SDK 与示例。SDK、公共协议、构建工具和服务端统一放在 `pkgs/`，示例和调研分别维护；运行时仍使用已验证的固定 Flutter / Dart / DDM 工具链，不依赖官方 Flutter 的通用热更新能力。

## 目录

```text
pkgs/
  mini_app_sdk/       App、导航、共享组件及内部运行时实现
  mini_app_protocol/  .fma、分发元数据、host API 版本与验签协议
  mini_app_tool/      工程输入、bytecode 编译、打包
  mini_app_server/    独立的包存储、版本发布与下载服务
  dynamic_modules/   固定 Dart SDK 对应的 DDM loader
examples/
  mini_app_host/      功能示例宿主及真实 DDM 集成验收
  mini_apps/          Example A v1/v2、Example B 及共享业务源码
  mini_app_material/  示例宿主与动态包共用的业务 UI 白名单
tool/
  mini_app.sh        构建工具入口
  test.sh            分析与 package 测试
  use_ios_ddm.sh     固定 DDM Engine 的安装、检查和 Flutter 包装器
research/            原理与 SDK 契约调研
build/               生成产物，不提交
pubspec.yaml         Dart workspace 成员清单
```

宿主只保留配置与示例业务，通用准备、缓存、版本会话、路由、组件引用和资源释放仍在 SDK 内部。此次目录整理不改变 MiniApp 协议。

`pkgs/` 承载可复用的基础能力，按客户端运行、公共协议、构建工具和后台服务划分 package，各包不依赖 `examples/`。新增宿主和动态模块直接依赖公共 package，无需复制示例中的基础实现。`examples/` 保留业务页面、业务 UI 导出、接入配置、发布演示和集成验收编排；根 `tool/` 提供仓库开发检查及固定工具链的启动入口。

构建时通过 `--host` 指定一个宿主工程，通过重复的 `--module` 指定本次编译的模块工程。工具不要求这些工程属于同一个 workspace。本仓库使用根 Dart workspace 组织 SDK、工具和 MiniApp 示例；宿主通过 SDK 调用 `pkgs/dynamic_modules` 加载动态代码。示例的 Material 白名单位于 [mini_app_material](examples/mini_app_material/README.md)，通过 `package:mini_app_material/mini_app_material.dart` 供示例宿主与动态包共享。它属于宿主业务 UI 定义；新增宿主维护自己的 UI 开放策略和 dynamic interface。

CLI 只提供 `build`，配置预览使用 `build --dry-run`。服务端在 `pkgs/mini_app_server/` 独立启动；示例脚本负责调用发布接口。构建、上传和发布职责分开，上传能力后续设计。完整配置与命令见 [构建工具协议](pkgs/mini_app_tool/README.md)，服务接口见 [mini_app_server](pkgs/mini_app_server/README.md)。

## 环境与验证

MiniApp Example 启动后直接进入 Example A，首页展示详情编辑与返回、跨 App 选择颜色、Example B 的共享计数组件及提供方导航。版本发布通过独立 server 完成，离线验证通过停止真实服务并重启宿主完成。完成下面的固定工具链准备后，可一条命令启动：

```bash
SIMULATOR_ID=<simulator-udid> ./examples/mini_app_host/tool/run_demo.sh
```

脚本启动开发服务并发布演示版本，保持终端运行即可体验；Ctrl-C 停止服务后可以继续验证离线打开。完整说明见 [MiniApp Example](examples/mini_app_host/README.md)。

需要 macOS、Xcode / iOS Simulator，以及仓库对应的固定工具链：

- Flutter / Engine：`ca65e673b81f382debd360b837c0359597995119`
- Dart：`c3c8164fe3982662b1118c56911e739644bcdcfe`
- 根目录的 `flutter/`、`ios-ddm-artifacts.zip` 与 `.flutter-source-revision`。来源与已有结论见 [DDM 调研](flutter_ddm_artifacts.md)。

从仓库根目录按需要选择验证入口。普通检查会解析根 workspace 的依赖，执行 SDK、构建工具、独立服务端和 MiniApp 示例的静态分析及 package 测试：

```bash
./tool/use_ios_ddm.sh apply
./tool/test.sh
```

完整验收包含上述检查，再构建并安装 MiniApp 示例，验证在线下载、真实 DDM 页面与组件、版本更新/回退及重启后的离线缓存，无需先单独运行普通检查：

```bash
./examples/mini_app_host/tool/test_mini_app_mvp.sh
```

可通过 `SIMULATOR_ID=<udid>` 指定完整验收使用的模拟器。SDK 的运行时适配器测试位于 `pkgs/mini_app_sdk/test/runtime/`，通过公开宿主入口验证。

Flutter 命令使用 `./tool/use_ios_ddm.sh flutter ...`，避免普通 Flutter 工具覆盖 DDM Engine。源码归档的 Flutter 版本显示为 `0.0.0-unknown`；根 pubspec 保留原有 `leak_tracker_flutter_testing: 3.0.10` override，不修改 Flutter 源码。

## 声明动态模块

配置统一放在 package 的 `pubspec.yaml` 中，使用 `flutter_mini_app` 命名空间，不另设 `mini_app.yaml`。需要独立编译的 package 声明 `module`，版本直接复用 package 的 `version`：

```yaml
name: shop_app
version: 1.0.0
flutter_mini_app:
  module:
    entrypoint: lib/module.dart
    mini_app:
      app_id: shop
      build_id: release.1
      assets:
        logo.png: assets/logo.png
```

构建时通过 `--module` 指定该 package，不需要把业务模块加入宿主的 `dependencies`。普通依赖包不单独传入；构建工具自动执行宿主和模块工程的 `pub get`，复用 Dart 生成的依赖信息。模块入口仍需要 `@pragma('dyn-module:entry-point')`。

宿主声明入口与 dynamic interface：

```yaml
flutter_mini_app:
  host:
    entrypoint: lib/main.dart
    interface: dynamic_interface_mini_app.yaml
```

`host.entrypoint` 保留为显式配置，用于生成宿主 kernel；`lib/main.dart` 只是示例路径，实际宿主可以使用其他入口文件。

host API 版本由公共协议的 `miniAppHostApiVersion` 定义，工具自动写入 manifest 和 runtimeId，产物兼容性校验保留。宿主不再配置 `host_api_version`；旧工程需删除该字段。

构建只生成代码包和各版本的包清单。发布版本由服务端维护，示例脚本可调用发布接口；当前本地服务启动时所有 App 都未发布，需显式发布后才能查询到下载元数据。

通用工具按命令中的工程路径构建，不维护模块名或 App ID 的编译清单。以下示例显式传入 Example A v1/v2 和 Example B 三个动态包：

```bash
./tool/mini_app.sh build --host examples/mini_app_host \
  --module examples/mini_apps/example_a_v1 --module examples/mini_apps/example_a_v2 \
  --module examples/mini_apps/example_b \
  --dry-run

export MINI_APP_DEV_SIGNING_KEY=local-ddm-mvp-signing-key
./tool/mini_app.sh build --host examples/mini_app_host \
  --module examples/mini_apps/example_a_v1 --module examples/mini_apps/example_a_v2 \
  --module examples/mini_apps/example_b
```

构建完成后，独立启动开发服务：

```bash
./flutter/bin/cache/dart-sdk/bin/dart run pkgs/mini_app_server/bin/mini_app_server.dart \
  --repository examples/mini_app_host/build/mini_apps/debug/repository
```

在另一终端发布 Example A 和 Example B 的 `1.0.0`，再运行宿主：

```bash
curl -fsS -X POST 'http://127.0.0.1:8088/_admin/example_a/active?version=1.0.0'
curl -fsS -X POST 'http://127.0.0.1:8088/_admin/example_b/active?version=1.0.0'
```

服务重启后需重新发布。完整操作见 [MiniApp 宿主手动运行](examples/mini_app_host/README.md)；自动验收脚本会依次发布 v1、v2 并回退到 v1。

新增模块时在命令中增加 `--module <工程目录>`，不需要修改 tool。未声明 `mini_app` 的原始 DDM 模块只生成 bytecode；声明后同时生成签名 `.fma` 和按 App 分类的版本包清单。`build --dry-run` 只检查输入、展示计划，不执行 `pub get` 或编译。

默认输出位于 `<宿主工程>/build/mini_apps/<debug|release>/`，包含 `build.json`、`host.dill`、`modules/`、`runtime_id`、`runtime_compatibility.txt`，以及可选的 `repository/`。完整字段、校验和选项见 [构建工具协议](pkgs/mini_app_tool/README.md)。

## 更多

- [SDK 接入与 MiniApp 实现](pkgs/mini_app_sdk/README.md)
- [独立开发服务](pkgs/mini_app_server/README.md)
- [示例索引](examples/README.md)
- [MiniApp 宿主手动运行](examples/mini_app_host/README.md)
- [历史 DDM Release 包体测量](research/ddm-release-size-comparison.md)：原始实验的测量结果，不代表当前 MiniApp 的包体。

这是单 isolate、第一方代码的 MVP，不是第三方安全沙箱。本地仓库和 HMAC key 仅用于开发；生产签名需要独立私钥及宿主侧非对称验签。构建标记只管理产物，不下发路由；页面与共享组件仍由 `MiniApp` 工厂定义。
