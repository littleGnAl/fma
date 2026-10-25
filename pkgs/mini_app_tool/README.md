# mini_app_tool

面向本仓库固定 Flutter DDM 工具链的构建 CLI。公共命令是 `list`、`build`、`serve`；通过 `--host` 指定一个宿主工程，通过重复的 `--module` 指定本次编译的模块工程。配置来自各工程的 pubspec，不要求这些工程属于同一个 workspace。

## 输入与构建契约

1. 从 `--host`、`--module` 指定的目录读取 pubspec；路径可以是绝对路径或相对调用者当前目录的路径。
2. 宿主声明 `flutter_mini_app.host`，每个显式传入的模块声明 `flutter_mini_app.module`。普通依赖包无需作为模块传入。
3. `build` 自动为宿主和模块工程执行 `pub get`，分别使用 Dart 生成的实际依赖信息；同一 workspace 的成员仍可使用其根依赖文件。
4. 使用宿主声明的入口和 dynamic interface，编译一次宿主 kernel。
5. 按 package 名排序遍历本次传入的模块，逐一调用固定 `dart2bytecode`。
6. 原始模块输出 bytecode；带 `mini_app` 的模块再生成签名 `.fmp`、资源和各版本的包清单。

所有自定义构建配置统一使用 pubspec 的 `flutter_mini_app` 命名空间，不读取单独的 `mini_app.yaml`。增加模块时在命令中追加 `--module <工程目录>`，不需要修改工具或把模块加入宿主的 `dependencies`。模块自己的业务依赖由 Dart 解析；共享 SDK 和公共 API 必须与宿主兼容，加入新的宿主 API 时仍需主动修改 dynamic interface。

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

工具生成 library prefix，不再由脚本重复维护：

- MiniApp：`miniapp/<appId>/<version>/<buildId>`
- 原始 DDM：`ddm/<packageName>/<version>`

同一构建中重复 App/版本或重复 prefix 会报错。不同版本可以对应同一 App，但同一版本不能在本次构建中提供两个 build。

### 宿主声明

```yaml
flutter_mini_app:
  host:
    entrypoint: lib/main.dart
    interface: dynamic_interface_mini_app.yaml
    host_api_version: 2
```

入口和 interface 均相对宿主 package；当前 SDK 只支持 host API 2。interface 是既有 DDM API 白名单，不是动态模块注册表。

### 构建与发布

`build` 只生成代码包和各版本的包清单，不选择发布版本。服务端或示例脚本通过发布操作决定当前提供哪个版本；发布、更新或回退已有包不需要重新编译。

为避免静默忽略拼写错误，工具对上述自定义配置的未知字段报错。工程路径由命令显式指定；工程内部的入口、interface 和资源禁止绝对路径、`..`、空路径段或指向 package 外的符号链接。配置错误、缺少模块、依赖准备失败与编译失败均返回非零退出码。

### 旧配置迁移

- 顶层 `dynamic_module` 移到 `flutter_mini_app.module`。
- 顶层 `dynamic_module_host` 移到 `flutter_mini_app.host`。
- 删除模块的 `mini_app.initial` 和宿主的 `dev_repository`；发布版本改由服务端或示例脚本维护。
- 删除 `module.group`、`host.groups` 和 `--group` 参数。
- 删除 `--workspace` 参数；通过 `--host`、`--module` 直接指定工程，不再按 workspace 成员发现模块。

旧字段会明确报迁移错误，即使同时存在新字段也不会合并或回退。标准 pubspec 的 `name`、`version`、依赖和 `workspace` 位置不变；无需修改 MiniApp SDK 或运行时协议。

## 命令

以下示例在仓库根目录执行。`tool/mini_app.sh` 使用固定 Dart 调用 CLI，并保留调用者的当前目录。

```bash
# 查看显式传入模块的元数据
./tool/mini_app.sh list \
  --module examples/mini_apps/hello_v1 --module examples/mini_apps/hello_v2

# 查看输入、输出路径和依赖准备计划，不执行 pub get 或编译、不写项目
./tool/mini_app.sh build --host examples/mini_app_host \
  --module examples/mini_apps/hello_v1 --module examples/mini_apps/hello_v2 \
  --dry-run

# 签名打包。CLI 不内置默认 key；示例脚本的开发 key 仅用于演示
MINI_APP_DEV_SIGNING_KEY=local-ddm-mvp-signing-key \
  ./tool/mini_app.sh build --host examples/mini_app_host \
    --module examples/mini_apps/hello_v1 --module examples/mini_apps/hello_v2

# 原始模块没有 .fmp，不需要签名 key；依赖也由构建工具自动准备
./tool/mini_app.sh build --host examples/ddm_experiments/host \
  --module examples/ddm_experiments/feature_hello \
  --module examples/ddm_experiments/feature_math \
  --module examples/ddm_experiments/feature_widget \
  --flutter-root "$PWD/flutter"

# 本地开发仓库，可同时提供多个 App
./tool/mini_app.sh serve \
  --repository examples/mini_app_host/build/mini_apps/debug/repository --port 8088
```

服务启动后，在另一终端显式发布示例的 hello `1.0.0`：

```bash
curl -fsS -X POST 'http://127.0.0.1:8088/_admin/hello/active?version=1.0.0'
```

其他构建参数：

- `--host <工程目录>`：`build` 必填，只接收一个宿主。
- `--module <工程目录>`：可重复；`build` 与 `list` 都需要至少一个模块。只处理显式传入的模块，不扫描其他目录。
- `--mode debug|release`：默认 debug；release 必须先安装匹配 Release DDM Engine。
- `--entrypoint <file>`、`--interface <file>`：覆盖宿主字段，仍为宿主 package 内相对路径。
- `--flutter-root <path>`：可通过此参数或环境变量 `FLUTTER_ROOT` 指定固定工具链；仓库 wrapper 默认使用仓库的 `flutter/`。归档工具链使用 Flutter 目录旁的 `.flutter-source-revision` 校验，Git checkout 须匹配固定 revision。
- `--output <path>`：相对宿主工程，必须位于宿主的 `build/` 下。默认 `build/mini_apps/<mode>`。

`runMiniAppTool` 是与可执行文件共享的 Dart 命令入口。其余配置、编译和服务实现位于 `lib/src/`。

`--dry-run` 的 `dependencyCommands` 列出依赖准备命令；编译参数在实际 `pub get` 后根据生成的包配置确定，预览不猜测尚未解析的依赖路径。

本仓库仍通过 Dart workspace 组织 MiniApp 示例与原始 DDM 示例，通过普通 path dependency 复用 `dynamic_modules` 与 `host_api`。这是依赖组织方式，不是构建工具的前提。独立目录中的宿主和模块也使用相同命令；无需手工维护 `package_config.json`。实验操作见 [原始 DDM 实验](../../examples/ddm_experiments/README.md)。

## 产物与失败保护

```text
<宿主工程>/build/mini_apps/<mode>/
  build.json                 模块及产物、runtimeId
  host.dill
  modules/<package>.bytecode
  runtime_compatibility.txt   兼容性指纹输入
  runtime_id
  repository/                仅在有 mini_app 声明时生成
    packages/<appId>-<version>-<sha256>.fmp
    releases/<appId>.versions.json
```

每个 `.fmp` 包含 manifest schema 2、单个 main bytecode 和声明的 assets，并在写入仓库前重新验签。文件名包含内容哈希，避免不同 App 名/版本组合碰撞或可变 URL 被 immutable 缓存。

构建清单 `build.json` / `--dry-run` 使用 schema 2，只记录模块、产物和兼容信息，不包含 `devRepository` 或发布状态。仓库版本清单使用 schema 1，记录 `appId` 及全部版本的包元数据，不包含 `initialActiveVersion`。`list` 只输出模块清单。旧 schema 1 的本工具输出目录仍可安全重建；`.fmp` schema 2 不变。

runtimeId 绑定固定 Flutter/Dart revision、实际 Engine、平台 dill、host dill、dynamic interface、编译快照、宿主依赖信息、模式和 host API 版本。工具链、宿主或公共接口变化后应同时重建宿主和所有对应包，不复用旧 runtimeId。

编译和打包先写入临时目录；全部成功才替换最终目录。已有目录没有本工具 `build.json` 标识时拒绝覆盖，依赖准备或编译失败均保留上一份成功产物。自定义输出不能是文件、符号链接或宿主 `build/` 外目录。同一输出目录不要并发构建。

## 开发仓库服务

仅监听 IPv4 loopback，启动时读取所有 App 的版本清单，没有硬编码 App ID。所有 App 初始均未发布，不按版本号大小或清单顺序自动选择版本：

- `GET /health`
- `GET /releases/<appId>.json`：当前开发发布元数据，禁止缓存；未知或未发布的 App 返回 404。
- `GET /packages/<catalog 中的包名>`：只提供 catalog 中引用的包。
- `POST /_admin/<appId>/active?version=<version>`：发布或切换已有版本，不改变正在运行的 App 会话；未知版本返回 400。

管理端点仅用于示例发布/回退；发布状态保存在服务内存中，重启后恢复未发布，需再次执行发布操作。此服务不是生产发布控制面。HMAC 签名同样仅用于开发，不能用作不可信第三方代码的隔离或授权边界。

## 测试

根目录 `./tool/test.sh` 为本仓库主项目和实验 workspace 分别解析依赖，覆盖两边示例的静态分析，并运行本包的公开命令测试。纯 Dart 包使用 `dart test`，依赖 Flutter 的包使用 `flutter test`。CLI 测试验证显式工程输入、自动依赖准备、独立模块依赖、配置校验、构建不携带发布状态、真实 bytecode 编译、签名资源打包和失败时保留旧产物；无需修改 Flutter 源码或缓存。服务测试通过公开 `serve` 命令与 HTTP 接口验证显式发布和版本切换。测试前仍需按根 README 安装 DDM Engine。

完整真实 MiniApp 页面与在线/离线验收在 `examples/mini_app_host/tool/test_mini_app_mvp.sh`，不以 CLI 测试替代。
