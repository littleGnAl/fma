# Flutter MiniApp

基于 Flutter DDM 的第一方 MiniApp SDK 与示例。公共 SDK、构建工具、示例和调研分别维护；运行时仍使用已验证的固定 Flutter / Dart / DDM 工具链，不依赖官方 Flutter 的通用热更新能力。

## 目录

```text
pkgs/
  mini_app_sdk/       App、导航、共享组件及内部运行时实现
  mini_app_runtime/   兼容入口，转导出 SDK 宿主 API
  mini_app_protocol/  .fmp 格式、校验、签名协议
  mini_app_tool/      工程输入、bytecode 编译、打包、本地仓库
  dynamic_modules/   固定 Dart SDK 对应的 DDM loader
examples/
  mini_app_host/     SDK 宿主及真实 DDM 集成验收
  mini_apps/         hello v1/v2 与普通共享 Dart 包
  host_api/          示例宿主开放的 Flutter API facade
  ddm_experiments/   独立 workspace，包含实验宿主、原始模块和体积对比
tool/
  mini_app.sh        构建工具入口
  test.sh            分析与 package 测试
  use_ios_ddm.sh     固定 DDM Engine 的安装、检查和 Flutter 包装器
research/            原理与 SDK 契约调研
build/               生成产物，不提交
pubspec.yaml         Dart workspace 成员清单
```

宿主只保留配置与示例业务，通用准备、缓存、版本会话、路由、组件引用和资源释放仍在 SDK 内部。此次目录整理不改变 MiniApp 协议。

构建时通过 `--host` 指定一个宿主工程，通过重复的 `--module` 指定本次编译的模块工程。工具不要求这些工程属于同一个 workspace。本仓库仍使用 Dart workspace 组织 MiniApp 示例和原始 DDM 实验；`dynamic_modules` 与 `host_api` 通过 path dependency 复用。

## 环境与验证

需要 macOS、Xcode / iOS Simulator，以及仓库对应的固定工具链：

- Flutter / Engine：`ca65e673b81f382debd360b837c0359597995119`
- Dart：`c3c8164fe3982662b1118c56911e739644bcdcfe`
- 根目录的 `flutter/`、`ios-ddm-artifacts.zip` 与 `.flutter-source-revision`。来源与已有结论见 [DDM 调研](flutter_ddm_artifacts.md)。

从仓库根目录执行：

```bash
./tool/use_ios_ddm.sh apply
PUB_HOSTED_URL=https://pub.flutter-io.cn ./flutter/bin/cache/dart-sdk/bin/dart pub get
./tool/test.sh
./examples/mini_app_host/tool/test_mini_app_mvp.sh
```

`tool/test.sh` 为主项目和实验 workspace 分别解析依赖，并覆盖 SDK、构建工具及两边示例的静态分析。最后一项会构建并安装 MiniApp 示例，验证在线下载、真实 DDM 页面与组件、版本更新/回退及重启后的离线缓存。可通过 `SIMULATOR_ID=<udid>` 指定验收模拟器。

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
    host_api_version: 2
```

构建只生成代码包和各版本的包清单。发布版本由服务端或示例脚本维护；本地服务启动时所有 App 都未发布，需显式发布后才能查询到下载元数据。

通用工具按命令中的工程路径构建，不维护模块名或 App ID 的编译清单。以下示例显式传入 hello 的两个测试包：

```bash
./tool/mini_app.sh list \
  --module examples/mini_apps/hello_v1 --module examples/mini_apps/hello_v2
./tool/mini_app.sh build --host examples/mini_app_host \
  --module examples/mini_apps/hello_v1 --module examples/mini_apps/hello_v2 \
  --dry-run

export MINI_APP_DEV_SIGNING_KEY=local-ddm-mvp-signing-key
./tool/mini_app.sh build --host examples/mini_app_host \
  --module examples/mini_apps/hello_v1 --module examples/mini_apps/hello_v2
./tool/mini_app.sh serve \
  --repository examples/mini_app_host/build/mini_apps/debug/repository
```

在另一终端发布示例的 hello `1.0.0`，再运行宿主：

```bash
curl -fsS -X POST 'http://127.0.0.1:8088/_admin/hello/active?version=1.0.0'
```

服务重启后需重新发布。完整操作见 [MiniApp 宿主手动运行](examples/mini_app_host/README.md)；自动验收脚本会依次发布 v1、v2 并回退到 v1。

新增模块时在命令中增加 `--module <工程目录>`，不需要修改 tool。未声明 `mini_app` 的原始 DDM 模块只生成 bytecode；声明后同时生成签名 `.fmp` 和按 App 分类的版本包清单。`list` 和 `--dry-run` 只检查输入、展示计划，不执行 `pub get` 或编译。

默认输出位于 `<宿主工程>/build/mini_apps/<debug|release>/`，包含 `build.json`、`host.dill`、`modules/`、`runtime_id`、`runtime_compatibility.txt`，以及可选的 `repository/`。完整字段、校验和选项见 [构建工具协议](pkgs/mini_app_tool/README.md)。

## 更多

- [SDK 接入与 MiniApp 实现](pkgs/mini_app_sdk/README.md)
- [示例索引](examples/README.md)
- [MiniApp 宿主手动运行](examples/mini_app_host/README.md)
- [原始 DDM 实验](examples/ddm_experiments/README.md)

这是单 isolate、第一方代码的 MVP，不是第三方安全沙箱。本地仓库和 HMAC key 仅用于开发；生产签名需要独立私钥及宿主侧非对称验签。构建标记只管理产物，不下发路由；页面与共享组件仍由 `MiniApp` 工厂定义。
