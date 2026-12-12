# mini_app_tool

面向当前固定 Flutter DDM 工具链的构建打包 CLI。通过 `--host` 指定一个宿主工程，通过重复的 `--module` 指定本次编译的模块工程。配置来自各工程的 pubspec，不要求这些工程属于同一个 workspace。

CLI 只提供 `build`；配置预览由 `build --dry-run` 承担。开发服务由独立的 [mini_app_server](../mini_app_server/README.md) 提供。

## 构建流程

1. 从 `--host`、`--module` 指定的目录读取 pubspec；路径可以是绝对路径或相对调用者当前目录的路径。
2. 宿主声明 `flutter_mini_app.host`，每个显式传入的模块声明 `flutter_mini_app.module`。普通依赖包无需作为模块传入。
3. `build` 自动为宿主和模块工程执行 `pub get`，分别使用 Dart 生成的实际依赖信息；同一 workspace 的成员仍可使用其根依赖文件。
4. 使用宿主声明的入口和 dynamic interface，编译一次宿主 kernel。
5. 按 package 名排序遍历本次传入的模块，逐一调用固定 `dart2bytecode`。
6. 原始模块输出 bytecode；带 `mini_app` 的模块再生成签名 `.fma`、资源和各版本的包清单。

所有自定义构建配置统一使用 pubspec 的 `flutter_mini_app` 命名空间，不读取单独的 `mini_app.yaml`。增加模块时在命令中追加 `--module <工程目录>`，不需要修改工具或把模块加入宿主的 `dependencies`。模块自己的业务依赖由 Dart 解析；共享 SDK 和公共 API 必须与宿主兼容，加入新的宿主 API 时仍需主动修改 dynamic interface。

`package_config.json` 是 Dart 的依赖解析结果，由 `pub get` 生成并供编译器使用，不是 MiniApp 的配置项。独立工程使用各自生成的依赖信息；同一 workspace 的成员可以使用根配置。工具复用这些结果，不另建依赖解析或版本管理机制。

### 模块声明

```yaml
name: shop_app_v1
version: 1.0.0
flutter_mini_app:
  module:
    entrypoint: lib/module.dart
    mini_app:
      app_id: shop
      build_id: release.1
      assets:
        message.txt: assets/message.txt
```

- `entrypoint`：必填，package 内已有的 Dart 入口文件；仍需 DDM entry-point pragma。
- `version`：必填，使用标准 pubspec 的语义化版本，不重复声明。
- `mini_app`：可选；不填时只产出原始 DDM bytecode。
- `mini_app.app_id`、`build_id`：打包时必填，允许字母、数字、点、下划线和连字符，首字符须为字母或数字。
- `mini_app.assets`：可选，资源逻辑路径到 package 内文件路径的映射。无目录通配符；资源路径仍由 App scope 访问。

除标准 `version` 外，上述字段均位于 `flutter_mini_app.module` 下。普通共享包不添加该标记；只输出原始 DDM bytecode 的模块仅需配置 `entrypoint`。

`build_id` 标识应用版本对应的构建，参与 library prefix、SDK 缓存键以及发布元数据与包的一致性校验，继续由模块显式声明。未声明 `mini_app` 时输出原始 bytecode，保留这一通用构建能力。

工具生成 library prefix，不再由脚本重复维护：

- MiniApp：`miniapp/<appId>/<version>/<buildId>`
- 原始 DDM：`ddm/<packageName>/<version>`

同一次构建中，模块 package 名、App/版本组合和 library prefix 均不能重复。不同版本可以对应同一 App，但同一版本不能在本次构建中提供两个 build。

### 宿主声明

```yaml
flutter_mini_app:
  host:
    entrypoint: lib/main.dart
    interface: dynamic_interface_mini_app.yaml
```

`entrypoint` 保留为显式配置，声明用于生成宿主 kernel 的 Dart 入口。`lib/main.dart` 是示例的入口，实际项目可以指定其他文件；单宿主仅表示一次构建针对一个宿主，不限制入口文件名。

入口和 interface 均相对宿主 package。interface 是既有 DDM API 白名单，不是动态模块注册表。

host API 版本由公共协议的 `miniAppHostApiVersion` 定义，工具自动写入 manifest 并纳入 runtimeId；产物中的协议版本和 SDK 兼容性校验继续保留。当前协议值为 `2`，不从宿主或模块的 pubspec `version` 推导。宿主配置不再接受 `host_api_version`，旧工程需删除该字段。

CLI 的 `--entrypoint`、`--interface` 覆盖值优先于 pubspec；两者仍为宿主 package 内的相对路径，可用于本次构建选择不同的宿主入口或接口文件。

### 资源下发

```yaml
assets:
  message.txt: assets/message.txt
```

左侧是包内资源的逻辑名称，右侧是相对模块工程的源文件路径。构建工具将资源写入 `.fma` 的 `assets/<逻辑名称>`，记录大小和 SHA-256；SDK 随整包下载、缓存和校验，再通过 `scope.assets.bytes('message.txt')` 读取。

当前没有适配 Flutter 的 `Image.asset`、`rootBundle` 或 `AssetBundle` 查找机制。

### 构建与发布

`build` 只生成代码包和各版本的包清单，不选择发布版本。服务端维护当前提供的版本，示例脚本通过调用发布接口演示切换；发布、更新或回退已有包不需要重新编译。

`build` 从宿主入口生成 `host.dill`，供模块编译与校验使用，不生成完整宿主 App。实际宿主 App 由 Flutter 构建，应使用与模块编译相匹配的入口、dynamic interface 和工具链。现有 iOS 示例脚本针对自己的 `lib/main.dart`，不代表通用 CLI 只能支持该入口。

为避免静默忽略拼写错误，工具对上述自定义配置的未知字段报错。工程路径由命令显式指定；工程内部的入口、interface 和资源禁止绝对路径、`..`、空路径段或指向 package 外的符号链接。配置错误、缺少模块、依赖准备失败与编译失败均返回非零退出码。

### 旧配置迁移

- 顶层 `dynamic_module` 移到 `flutter_mini_app.module`。
- 顶层 `dynamic_module_host` 移到 `flutter_mini_app.host`。
- 删除模块的 `mini_app.initial` 和宿主的 `dev_repository`；发布版本改由服务端维护，示例脚本调用发布接口。
- 删除 `module.group`、`host.groups` 和 `--group` 参数。
- 删除 `--workspace` 参数；通过 `--host`、`--module` 直接指定工程，不再按 workspace 成员发现模块。
- 删除宿主的 `host_api_version` 输入，工具使用公共协议版本；包内 `hostApiVersion` 和 runtimeId 的兼容性约束保留。
- `list` 改用 `build --dry-run`；`serve` 改用独立 `mini_app_server` 入口。

旧字段会明确报配置或迁移错误，即使同时存在新字段也不会合并或回退。标准 pubspec 的 `name`、`version`、依赖和 `workspace` 位置不变；包内协议格式和 SDK 兼容性约束保留。

## CLI：build

以下示例在仓库根目录执行。`tool/mini_app.sh` 使用固定 Dart 调用 CLI，并保留调用者的当前目录。

```bash
# 查看输入、输出路径和依赖准备计划，不执行 pub get 或编译、不写项目
./tool/mini_app.sh build --host examples/mini_app_host \
  --module examples/mini_apps/example_a_v1 --module examples/mini_apps/example_a_v2 \
  --dry-run

# 签名打包。CLI 不内置默认 key；示例脚本的开发 key 仅用于演示
MINI_APP_DEV_SIGNING_KEY=local-ddm-mvp-signing-key \
  ./tool/mini_app.sh build --host examples/mini_app_host \
    --module examples/mini_apps/example_a_v1 --module examples/mini_apps/example_a_v2
```

其他构建参数：

- `--host <工程目录>`：`build` 必填，只接收一个宿主。
- `--module <工程目录>`：可重复；`build` 需要至少一个模块。只处理显式传入的模块，不扫描其他目录。
- `--mode debug|release`：默认 debug；release 必须先安装匹配 Release DDM Engine。
- `--entrypoint <file>`、`--interface <file>`：覆盖宿主字段，仍为宿主 package 内相对路径。
- `--flutter-root <path>`：可通过此参数或环境变量 `FLUTTER_ROOT` 指定固定工具链；仓库 wrapper 默认使用仓库的 `flutter/`。归档工具链使用 Flutter 目录旁的 `.flutter-source-revision` 校验，Git checkout 须匹配固定 revision。
- `--output <path>`：相对宿主工程，必须位于宿主的 `build/` 下。默认 `build/mini_apps/<mode>`。

`runMiniAppTool` 是与可执行文件共享的 Dart 命令入口。配置与编译实现位于 `lib/src/`；本包不包含服务实现，也不依赖服务端 package。

`--dry-run` 的 `dependencyCommands` 列出依赖准备命令；编译参数在实际 `pub get` 后根据生成的包配置确定，预览不猜测尚未解析的依赖路径。

## 产物与失败保护

```text
<宿主工程>/build/mini_apps/<mode>/
  build.json                 模块及产物、runtimeId
  host.dill
  modules/<package>.bytecode
  runtime_compatibility.txt   兼容性指纹输入
  runtime_id
  repository/                仅在有 mini_app 声明时生成
    packages/<appId>-<version>-<sha256>.fma
    releases/<appId>.versions.json
```

每个 `.fma` 包含 manifest schema 2、单个 main bytecode 和声明的 assets，并在写入仓库前重新验签。文件名包含内容哈希，避免不同 App 名/版本组合碰撞或可变 URL 被 immutable 缓存。

构建清单 `build.json` / `--dry-run` 使用 schema 2，只记录模块、产物和兼容信息，不包含 `devRepository` 或发布状态。仓库版本清单使用 schema 1，记录 `appId` 及全部版本的包元数据，不包含 `initialActiveVersion`。`repository/` 是当前包与版本清单的产物目录，不包含构建工具选定的发布版本。旧 schema 1 的本工具输出目录仍可安全重建；`.fma` schema 2 不变。

runtimeId 绑定固定 Flutter/Dart revision、实际 Engine、平台 dill、host dill、dynamic interface、编译快照、宿主依赖信息、模式和 host API 版本。工具链、宿主或公共接口变化后应同时重建宿主和所有对应包，不复用旧 runtimeId。

编译和打包先写入临时目录；全部成功才替换最终目录。预览和实际构建都检查已有目录，缺少本工具的常规 `build.json` 文件或使用符号链接作为标识时拒绝覆盖，依赖准备或编译失败均保留上一份成功产物。自定义输出不能是文件、符号链接或宿主 `build/` 外目录。同一输出目录不要并发构建。

## 发布与验证

构建完成后，将 `repository/` 目录传给 [mini_app_server](../mini_app_server/README.md)，再调用发布接口。开发服务只读取包和版本清单，重启后需要重新发布。现成命令见[分步构建与启动服务](../../examples/mini_app_host/README.md#分步构建与启动服务)。

在仓库根目录运行 `./tool/setup.sh` 和 `./tool/test.sh`。CLI 测试通过公开命令入口覆盖独立工程与 workspace、真实 bytecode 编译、签名打包、输出目录保护和失败回滚。iOS 端到端验收见[宿主示例](../../examples/mini_app_host/README.md#自动验收)。
