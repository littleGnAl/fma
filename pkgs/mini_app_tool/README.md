# mini_app_tool

面向当前固定 Flutter DDM 工具链的构建打包 CLI。通过 `--host` 指定一个宿主工程，通过重复的 `--module` 指定本次编译的模块工程。配置来自各工程的 pubspec，不要求这些工程属于同一个 workspace。

CLI 只提供 `build`；配置预览由 `build --dry-run` 承担。开发服务由独立的 [mini_app_server](https://github.com/littleGnAl/fma/blob/main/pkgs/mini_app_server/README.md) 提供。

## 已确认职责与实现状态

| 能力 | 已确认目标 | 当前实现 |
| --- | --- | --- |
| `build` | 当前 MVP 的 CLI 核心命令，负责依赖准备、编译和打包 | 已实现，继续保留 |
| 配置校验与预览 | 由 `build` 和 `build --dry-run` 承担 | 已实现 |
| host API 协议版本 | 由公共协议定义，工具自动写入 manifest 和 runtimeId | 已实现，宿主不再填写该字段 |
| `list`、`serve` | 从构建 CLI 移除 | 已移除；预览使用 `build --dry-run`，服务使用独立入口 |
| HTTP 服务、版本发布与回退 | 由 `pkgs/mini_app_server` 独立 package 负责，示例脚本调用服务端完成演示 | 已拆出服务实现、入口与测试 |
| 上传包 | 后续由 CLI 支持，命令和接口届时再设计 | 未实现，不作为本轮对齐的阻塞项 |
| 选择发布版本 | 由服务端维护，示例脚本可调用发布接口；上传包不等于发布 | 已与构建分离 |

单宿主表示一次构建针对一个宿主，不限制工程目录或入口文件名。精简以职责清晰、减少重复为准；有实际项目差异的配置继续保留。

## 输入与构建契约（沿用现有规则）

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

### 资源下发（已有能力）

```yaml
assets:
  message.txt: assets/message.txt
```

左侧是包内资源的逻辑名称，右侧是相对模块工程的源文件路径。构建工具将资源写入 `.fma` 的 `assets/<逻辑名称>`，记录大小和 SHA-256；SDK 随整包下载、缓存和校验，再通过 `scope.assets.bytes('message.txt')` 读取。

当前没有适配 Flutter 的 `Image.asset`、`rootBundle` 或 `AssetBundle` 查找机制；本轮不把这些能力写成已实现。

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

本仓库通过根 Dart workspace 组织 SDK、工具和 MiniApp 示例；加载器保留在 `pkgs/dynamic_modules`，Material 白名单由示例业务 UI 包 `examples/mini_app_material` 提供，导入 URI 为 `package:mini_app_material/mini_app_material.dart`。新增宿主维护自己的 UI 开放策略；框架的通用运行能力由 SDK 提供。这是依赖组织方式，不是构建工具的前提。独立目录中的宿主和模块也使用相同命令；无需手工维护 `package_config.json`。早期实验的 [历史 Release 包体测量](https://github.com/littleGnAl/fma/blob/main/research/ddm-release-size-comparison.md)保留为研究资料，不代表当前 MiniApp 的量测。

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

编译和打包先写入临时目录；全部成功才替换最终目录。已有目录没有本工具 `build.json` 标识时拒绝覆盖，依赖准备或编译失败均保留上一份成功产物。自定义输出不能是文件、符号链接或宿主 `build/` 外目录。同一输出目录不要并发构建。

## 与独立服务端的协议边界

SDK 相关通用实现统一位于 `pkgs/`，服务端作为独立 package 位于 `pkgs/mini_app_server/`。它负责包存储、版本发布与回退，并向 SDK 提供发布元数据和下载接口。CLI 负责构建打包，后续可通过上传接口交付产物。两者通过共享的包格式和元数据协议对接，分别维护实现；服务端不依赖 CLI 的实现代码或构建流程。

公共协议由 `pkgs/mini_app_protocol/` 承载，CLI、SDK 和服务端按各自职责使用。`examples/` 仅保留示例应用、接入配置和调用服务的演示脚本，服务实现与服务测试随独立 package 放在 `pkgs/mini_app_server/`。

共享约定包括 `.fma` 与 manifest 格式、应用和构建标识、runtimeId、包哈希及大小。服务端与 SDK 之间还约定发布元数据和下载接口；这些接口不属于 CLI 的运行职责。未来 CLI 的上传接口按服务端协议接入，上传与发布继续分开。

`build.json`、`host.dill` 和本地输出目录是构建工具的产物组织方式，不要求服务端读取宿主 pubspec、复现构建目录或调用编译器。当前开发服务直接读取 `repository/` 中的包和版本清单，仅是示例的本地产物导入方式。

`mini_app_protocol` 提供 `.fma` 格式、校验、签名、host API 版本，以及包元数据、版本清单和发布元数据的共享定义。CLI、服务端和 SDK 使用这些定义，HTTP 传输与发布状态分别由各自实现负责。

服务入口、实现与测试均位于 [mini_app_server](https://github.com/littleGnAl/fma/blob/main/pkgs/mini_app_server/README.md)，示例脚本负责启动与调用。HTTP 接口和内存发布状态沿用现有 MVP 行为；宿主操作见 [示例服务](https://github.com/littleGnAl/fma/blob/main/examples/mini_app_host/README.md#分步构建与启动服务)。

### 职责范围

- CLI 提供 `build`（含 `--dry-run`）；CLI 与服务端分别依赖公共协议，CLI 不依赖服务端实现。
- 工具使用公共 host API 版本生成 manifest 和 runtimeId，保留产物校验。
- 服务入口、实现和服务测试在 `pkgs/mini_app_server/`，保留现有 MVP 开发服务的 HTTP 接口、包下载、显式发布与回退行为，以及内存中的发布状态。
- 包和版本清单继续作为本地示例导入协议，由独立服务端读取；服务端不依赖 `build.json`、宿主 kernel 或宿主构建过程。示例脚本负责启动和调用服务。

服务持久化、生产后台能力和新的上传协议后续另行设计，不纳入本次迁移。

## 测试

根目录 `./tool/test.sh` 解析根 workspace 的依赖，覆盖 `pkgs/` 和 MiniApp 示例的静态分析，并运行本包的公开命令测试。纯 Dart 包使用 `dart test`，依赖 Flutter 的包使用 `flutter test`。CLI 测试验证显式工程输入、自动依赖准备、独立模块依赖、配置校验、构建不携带发布状态、公共 host API 版本写入、真实 bytecode 编译、签名资源打包和失败时保留旧产物；无需修改 Flutter 源码或缓存。服务测试在 `mini_app_server` 中通过独立命令与 HTTP 接口验证发布和版本切换。测试前仍需按根 README 安装 DDM Engine。

完整真实 MiniApp 页面与在线/离线验收在 `examples/mini_app_host/tool/test_mini_app_mvp.sh`，不以 CLI 测试替代。

配置校验和元数据预览通过 `build --dry-run` 测试；独立服务通过共享协议读取构建产物。SDK、Manager、Navigator、组件及在线/离线流程继续使用既有公开接口验收。
