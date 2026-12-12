# Flutter Dart Dynamic Modules (DDM) artifacts

## 相关提交

- Flutter 开启独立 DDM Builder 的提交：
  [2376fa02f1bee79dea0ee061695e205eed91f89c](https://github.com/flutter/flutter/commit/2376fa02f1bee79dea0ee061695e205eed91f89c)
- 对应 PR：
  [flutter/flutter#162855](https://github.com/flutter/flutter/pull/162855)
- Builder 使用的关键构建参数：
  `--gn-args=dart_dynamic_modules=true`
- Builder 配置：
  [linux_android_aot_engine_ddm.json](https://github.com/flutter/flutter/blob/2376fa02f1bee79dea0ee061695e205eed91f89c/engine/src/flutter/ci/builders/linux_android_aot_engine_ddm.json)

## 为什么 c4cd48e revision 中没有 DDM 产物

`c4cd48e186460b32d44585ce3c103271ab676355` 是 Flutter 3.19.6 使用的
Engine revision，生成于 2024 年，早于 2025 年 2 月加入的 DDM Builder。

- [Flutter 3.19.6 engine.version](https://github.com/flutter/flutter/blob/3.19.6/bin/internal/engine.version)
- [该 revision 的官方 GCS 目录](https://console.cloud.google.com/storage/browser/flutter_infra_release/flutter/c4cd48e186460b32d44585ce3c103271ab676355)

## 已确认包含 DDM 产物的 revision

Revision：`382be0028d370607f76215a9be322e5514b263e0`

- [官方 GCS 目录](https://console.cloud.google.com/storage/browser/flutter_infra_release/flutter/382be0028d370607f76215a9be322e5514b263e0)
- [可浏览的镜像目录](https://mirrors.huaweicloud.com/flutter/flutter_infra/flutter/382be0028d370607f76215a9be322e5514b263e0/)

### Android ARM64

| 模式 | 产物 | 大小 |
| --- | --- | ---: |
| Release | [android-arm64-release-ddm/artifacts.zip](https://storage.googleapis.com/flutter_infra_release/flutter/382be0028d370607f76215a9be322e5514b263e0/android-arm64-release-ddm/artifacts.zip) | 36.7 MiB |
| Debug | [android-arm64-ddm/artifacts.zip](https://storage.googleapis.com/flutter_infra_release/flutter/382be0028d370607f76215a9be322e5514b263e0/android-arm64-ddm/artifacts.zip) | 150.4 MiB |

Android ARM64 Release 目录中还包含：

- [linux-x64.zip](https://storage.googleapis.com/flutter_infra_release/flutter/382be0028d370607f76215a9be322e5514b263e0/android-arm64-release-ddm/linux-x64.zip)（2.3 MiB）
- [analyze-snapshot-linux-x64.zip](https://storage.googleapis.com/flutter_infra_release/flutter/382be0028d370607f76215a9be322e5514b263e0/android-arm64-release-ddm/analyze-snapshot-linux-x64.zip)（1.1 MiB）
- [symbols.zip](https://storage.googleapis.com/flutter_infra_release/flutter/382be0028d370607f76215a9be322e5514b263e0/android-arm64-release-ddm/symbols.zip)（37.6 MiB）

### Android x64

| 模式 | 产物 | 大小 |
| --- | --- | ---: |
| Release | [android-x64-release-ddm/artifacts.zip](https://storage.googleapis.com/flutter_infra_release/flutter/382be0028d370607f76215a9be322e5514b263e0/android-x64-release-ddm/artifacts.zip) | 36.8 MiB |
| Debug | [android-x64-ddm/artifacts.zip](https://storage.googleapis.com/flutter_infra_release/flutter/382be0028d370607f76215a9be322e5514b263e0/android-x64-ddm/artifacts.zip) | 98.7 MiB |

### DDM Dart SDK

- [dart-sdk-linux-x64-ddm.zip](https://storage.googleapis.com/flutter_infra_release/flutter/382be0028d370607f76215a9be322e5514b263e0/dart-sdk-linux-x64-ddm.zip)（131.8 MiB）

## DDM 产物命名规则

```text
android-arm64-ddm/
android-arm64-release-ddm/
android-x64-ddm/
android-x64-release-ddm/
dart-sdk-linux-x64-ddm.zip
```

其中 `ddm` 表示 Dart Dynamic Modules。上述文件存储于 Google Cloud
Storage（GCS），不是 Google Drive。

## Master 与 Stable 的 DDM 构建差异

截至 2026-08-20，最新 stable 是 Flutter 3.47.0（Dart 3.13.0）：

- Flutter release commit：`4cf24164269a5ebf0c16a028a00727d0e77bbb05`
- Engine artifact revision：`5f77625673248ee5846fbcaf5d3e1a3878386fd7`
- Engine content hash：`59d54a2b2896a6bbf356c94b7fac7b9e235bdacd`
- [Flutter 3.47.0 engine.version](https://github.com/flutter/flutter/blob/3.47.0/bin/internal/engine.version)
- [该 Engine revision 的官方 GCS 目录](https://console.cloud.google.com/storage/browser/flutter_infra_release/flutter/5f77625673248ee5846fbcaf5d3e1a3878386fd7)

该 stable revision 的普通 Engine 产物存在，但以下 DDM 产物均未生成：

```text
android-arm64-ddm/
android-arm64-release-ddm/
android-x64-ddm/
android-x64-release-ddm/
dart-sdk-linux-x64-ddm.zip
```

这不是上传遗漏。Flutter CI 将 Android AOT、Android Debug、Host 和 iOS 的
DDM Builder 都限制为只在 `master` 分支运行：

```yaml
- name: Linux linux_android_aot_engine_ddm
  enabled_branches:
    # Don't run this on release branches
    - master
  properties:
    release_build: "true"
```

- [Flutter 3.47.0 CI 配置](https://raw.githubusercontent.com/flutter/flutter/refs/tags/3.47.0/engine/src/flutter/.ci.yaml)
- [`ca65e673b81f382debd360b837c0359597995119` 的 CI 配置](https://github.com/flutter/flutter/blob/ca65e673b81f382debd360b837c0359597995119/engine/src/flutter/.ci.yaml#L308)

其中：

- `enabled_branches: master` 表示 DDM Builder 不在 stable 或 release
  candidate 分支运行。
- `release_build: "true"` 表示构建完成后上传到正式的
  `flutter_infra_release` bucket，并不表示 stable 分支会执行该 Builder。

因此，master commit 可以有官方 DDM 产物。例如：

- [master commit `ca65e673b81f382debd360b837c0359597995119`](https://github.com/flutter/flutter/commit/ca65e673b81f382debd360b837c0359597995119)
- [该 commit 的官方 GCS 目录](https://console.cloud.google.com/storage/browser/flutter_infra_release/flutter/ca65e673b81f382debd360b837c0359597995119)

Stable 源码中包含 DDM 代码和 Builder 配置，但官方 stable Engine/Dart SDK
没有使用 `dart_dynamic_modules=true` 构建。不能把 master 的 DDM Engine 与
stable 的普通 Engine/Dart SDK 混用。若需要与 Flutter 3.47.0 严格匹配的
DDM 产物，需要基于 `3.47.0` tag 自行构建：

```bash
cd engine/src
et build --config ci/android_release_arm64_ddm
```

## 与 Flutter tool 结合及 iOS 本地验证

Flutter tool 当前没有 `--enable-ddm` 或选择 `-ddm` 产物的参数。DDM 产物是
实验性的 Engine CI 输出；其中 iOS 的产物可以按 Flutter SDK cache 的目录结构
覆盖使用。Android DDM 压缩包不是当前 Flutter Gradle 插件所需的完整 Maven
产物结构，不能用同样方式直接接入普通的 `flutter run`。

对于 master commit
`ca65e673b81f382debd360b837c0359597995119`，iOS Debug DDM 产物同时包含：

- iOS 真机 arm64：`ci/ios_debug_ddm`
- Intel Mac 上的 iOS Simulator x64：`ci/ios_debug_sim_ddm`
- Apple Silicon 上的 iOS Simulator arm64：`ci/ios_debug_sim_arm64_ddm`

以上构建会合并为同一个：

- [ios-ddm/artifacts.zip](https://storage.googleapis.com/flutter_infra_release/flutter/ca65e673b81f382debd360b837c0359597995119/ios-ddm/artifacts.zip)（Debug）
- [ios-release-ddm/artifacts.zip](https://storage.googleapis.com/flutter_infra_release/flutter/ca65e673b81f382debd360b837c0359597995119/ios-release-ddm/artifacts.zip)（Release）
- [iOS DDM Builder 配置](https://github.com/flutter/flutter/blob/ca65e673b81f382debd360b837c0359597995119/engine/src/flutter/ci/builders/mac_ios_engine_ddm.json)

该 Builder 没有生成 `ios-profile-ddm`，因此目前不能用相同方式验证 Profile。

### 使用 Debug DDM Engine 运行模拟器

必须使用相同 commit 的 Flutter SDK，不能将该产物与 stable 3.47.0 混用：

```bash
FLUTTER_ROOT=/path/to/flutter
DDM_DIR=/tmp/flutter-ios-ddm

git -C "$FLUTTER_ROOT" checkout ca65e673b81f382debd360b837c0359597995119
"$FLUTTER_ROOT/bin/flutter" precache --ios

mkdir -p "$DDM_DIR"
curl -L \
  https://storage.googleapis.com/flutter_infra_release/flutter/ca65e673b81f382debd360b837c0359597995119/ios-ddm/artifacts.zip \
  -o "$DDM_DIR/artifacts.zip"
```

先备份普通 Debug Engine，再把 DDM 产物解压到 Flutter tool 使用的 `ios`
cache 目录：

```bash
mv \
  "$FLUTTER_ROOT/bin/cache/artifacts/engine/ios" \
  "$FLUTTER_ROOT/bin/cache/artifacts/engine/ios.normal"

mkdir -p "$FLUTTER_ROOT/bin/cache/artifacts/engine/ios"
ditto -x -k \
  "$DDM_DIR/artifacts.zip" \
  "$FLUTTER_ROOT/bin/cache/artifacts/engine/ios"
```

检查 `Flutter.xcframework` 中包含的真机和模拟器 slice：

```bash
plutil -p \
  "$FLUTTER_ROOT/bin/cache/artifacts/engine/ios/Flutter.xcframework/Info.plist"
```

然后选择模拟器并以 Debug 模式运行：

```bash
"$FLUTTER_ROOT/bin/flutter" devices
"$FLUTTER_ROOT/bin/flutter" run --debug -d <模拟器ID>
```

这样只能确认应用正在使用包含 Dynamic Module Interpreter 的 Flutter Engine。
Flutter tool 目前不会因此自动编译、下发或加载 Dart dynamic module；这些仍需
额外的 DDM 编译和加载流程。再次执行强制 `flutter precache` 或切换/升级 Flutter
revision，也可能把 cache 恢复为普通 Engine。

## Bytecode target 与 dynamic interface 透传结论

以下结论基于 Flutter commit
`ca65e673b81f382debd360b837c0359597995119` 及其绑定的 Dart SDK 工具链。

### `dart2bytecode` 的 target

`dart2bytecode` 生成的是 Dart VM bytecode，但 `--target` 表示 CFE（Dart 前端）
采用的 target model，不是另一套机器码或 Runtime。当前工具明确支持：

```text
vm (default)
flutter
flutter_runner
dart_runner
```

Flutter tool 编译普通 Flutter 宿主时使用 `TargetModel.flutter`。因此：

- 纯 Dart VM 宿主及 Dart SDK 官方 DDM 示例使用 `--target vm`。
- 以 Flutter App 为宿主、使用 Flutter patched platform dill，或者模块需要引用
  `dart:ui`/Flutter package 时，应使用 `--target flutter`。
- Flutter 模块编译时还应使用：
  `flutter/bin/cache/artifacts/engine/common/flutter_patched_sdk/platform_strong.dill`。
- 宿主基础 dill 与 dynamic module 应使用相同的 target model、platform dill、
  package config、Dart defines、dynamic interface 和 Dart SDK revision。

因此本项目后续的模块编译命令保留：

```bash
--target flutter
--platform "$FLUTTER_ROOT/bin/cache/artifacts/engine/common/flutter_patched_sdk/platform_strong.dill"
```

- [`dart2bytecode` 官方源码](https://dart.googlesource.com/sdk/+/refs/heads/base/pkg/dart2bytecode/lib/dart2bytecode.dart)
- [Flutter tool 设置 `TargetModel.flutter`](https://github.com/flutter/flutter/blob/ca65e673b81f382debd360b837c0359597995119/packages/flutter_tools/lib/src/build_system/targets/common.dart#L229)

### Flutter tool 可以透传 `--dynamic-interface`

Flutter tool 没有一等的 `--dynamic-interface` 或 `--enable-ddm` 用户参数，但
`flutter run` 和 `flutter build ios` 都支持隐藏的通用参数：

```text
--extra-front-end-options
```

该参数会原样加入 Dart frontend server 命令，所以 AOT 宿主可以这样编译：

```bash
flutter build ios \
  --release \
  --extra-front-end-options=--dynamic-interface=/absolute/path/dynamic_interface.yaml
```

`frontend_server_aot.dart.snapshot --help` 已确认当前绑定的 Dart SDK 支持：

```text
--dynamic-interface
--dump-detailed-dynamic-interface
```

相关 Flutter tool 实现：

- [`flutter run` 注册透传参数](https://github.com/flutter/flutter/blob/ca65e673b81f382debd360b837c0359597995119/packages/flutter_tools/lib/src/commands/run.dart#L460)
- [`flutter build ios` 注册透传参数](https://github.com/flutter/flutter/blob/ca65e673b81f382debd360b837c0359597995119/packages/flutter_tools/lib/src/commands/build_ios.dart#L907)
- [参数定义](https://github.com/flutter/flutter/blob/ca65e673b81f382debd360b837c0359597995119/packages/flutter_tools/lib/src/runner/flutter_command.dart#L999)
- [参数加入 frontend server 命令](https://github.com/flutter/flutter/blob/ca65e673b81f382debd360b837c0359597995119/packages/flutter_tools/lib/src/compile.dart#L397)

### AOT 与 Debug/JIT 的差异

参数能够到达 frontend server，并不代表所有编译模式都会应用 dynamic
interface。当前 frontend server 的处理方式是：

- 非增量编译：将 `dynamicInterfaceUri` 传给 `compileToKernel`，可以应用该接口。
- 增量编译：直接走 `IncrementalCompiler`，没有将 `dynamicInterfaceUri` 传入该
  分支。

Flutter Debug 会使用 `--incremental --initialize-from-dill`；Profile/Release 的
AOT Kernel 编译则是非增量编译。因此当前结论为：

| Flutter 场景 | 参数能否透传 | dynamic interface 是否用于宿主编译 |
| --- | ---: | ---: |
| `flutter build ios --release/profile` | 是 | 是 |
| `flutter run --release/profile` | 是 | 是，走 AOT |
| `flutter run` Debug | 是 | 否，当前增量分支未应用 |
| `flutter build ios --debug` | 是 | 否，当前也走增量编译 |

- [Flutter Debug 启用增量编译](https://github.com/flutter/flutter/blob/ca65e673b81f382debd360b837c0359597995119/packages/flutter_tools/lib/src/compile.dart#L381)
- [Flutter AOT 不使用增量初始化](https://github.com/flutter/flutter/blob/ca65e673b81f382debd360b837c0359597995119/packages/flutter_tools/lib/src/build_system/targets/common.dart#L292)
- [frontend server 的 dynamic interface 与增量分支](https://dart.googlesource.com/sdk/+/refs/tags/3.12.0-164.0.dev/pkg/frontend_server/lib/frontend_server.dart#613)

因此不需要为了 Release/AOT 宿主专门修改 Flutter tool，可以使用
`--extra-front-end-options` 透传。但仍需要单独生成一个非 AOT、非增量、带相同
dynamic interface 的 `host_no_aot.dill`，作为 `dart2bytecode --import-dill` 的
宿主基线。

iOS Simulator 只能走需要重点验证的 Debug/JIT 路径，不能认为仅透传参数就已
完成接入。后续需要验证自定义非增量 Kernel 的注入方案，或者补齐 frontend
server 的 incremental dynamic-interface 支持；这也与 Dart 官方将 AOT 作为
DDM 当前主要路径、JIT 集成仍不完整的说明一致。
