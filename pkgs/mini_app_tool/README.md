# mini_app_tool

面向本仓库固定 Flutter DDM 工具链的声明式构建 CLI。公共命令是 `list`、`build`、`serve`；一个 workspace 对应一个宿主，构建 workspace 中全部带标记的模块。配置来自 package pubspec，不维护模块名称清单，不扫描 Dart 源码猜测模块。

## 发现与构建契约

1. 读取 `--workspace` 根目录的 `pubspec.yaml.workspace`，按显式成员路径加载 pubspec。
2. 仅有 `flutter_mini_app.module` mapping 的 package 是独立动态模块；未标记的普通依赖不独立编译。
3. 使用宿主声明的入口和 dynamic interface，编译一次宿主 kernel。
4. 按 package 名排序遍历全部标记模块，逐一调用固定 `dart2bytecode`。
5. 原始模块输出 bytecode；带 `mini_app` 的模块再生成签名 `.fmp`、资源和 App 发布目录。

所有自定义构建配置统一使用 pubspec 的 `flutter_mini_app` 命名空间，不读取单独的 `mini_app.yaml`。增加模块只需注册 workspace 成员并声明标记。加入不兼容的宿主 API 时，仍需主动修改宿主的 dynamic interface；发现机制不会自动扩大宿主权限/API。

### 模块声明

```yaml
name: shop_app_v1
version: 1.0.0
resolution: workspace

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
  dev_repository:
    initial_versions:
      shop: 1.0.0
```

入口和 interface 均相对宿主 package；当前 SDK 只支持 host API 2。interface 是既有 DDM API 白名单，不是动态模块注册表。

### 开发仓库配置

`flutter_mini_app.dev_repository` 与 `host` 同级，配置当前宿主的开发仓库，只能出现在具有 `host` 声明的 package 中；不放到模块包或根 workspace 成员清单中。

- `initial_versions`：可选的 `app_id: version` mapping，版本必须是精确的语义化版本字符串，不接受范围或 `latest`。
- 未指定的 App 默认选择本次构建版本中的最低语义化版本。
- 显式配置必须指向 workspace 中声明的可打包 App 版本。未知 App、未知版本都在编译前报错，`--dry-run` 同样校验。
- 此配置只影响生成的开发仓库 catalog 的 `initialActiveVersion`；不进入模块声明、bytecode 或 `.fmp` manifest，不控制终端会话、健康晋升或生命周期。
- 修改后需重新 `build`，再启动 `serve`。运行中的服务不会自动读取 pubspec；本地管理端点临时切换版本，服务重启后恢复 catalog 的初始版本。

为避免静默忽略拼写错误，工具对上述自定义配置的未知字段报错。workspace 使用显式成员路径，不支持 glob；入口、interface 和资源禁止绝对路径、`..`、空路径段或指向 package 外的符号链接。配置错误、没有标记模块与编译失败均返回非零退出码。

### 旧配置迁移

- 顶层 `dynamic_module` 移到 `flutter_mini_app.module`。
- 顶层 `dynamic_module_host` 移到 `flutter_mini_app.host`。
- 删除模块的 `mini_app.initial`；在宿主的 `flutter_mini_app.dev_repository.initial_versions` 中写入对应 `app_id: version`。
- 删除 `module.group`、`host.groups` 和 `--group` 参数；构建当前 workspace 的全部标记模块。

旧字段会明确报迁移错误，即使同时存在新字段也不会合并或回退。标准 pubspec 的 `name`、`version`、依赖和 `workspace` 位置不变；无需修改 MiniApp SDK 或运行时协议。

## 命令

在仓库根目录执行；`tool/mini_app.sh` 使用固定 Dart 调用 `dart run mini_app_tool`。

```bash
# 输出 workspace 的全部标记包
./tool/mini_app.sh list

# 只看发现结果、输出路径和编译参数，不运行编译器、不写产物
./tool/mini_app.sh build --host examples/mini_app_host --dry-run

# 签名打包。CLI 不内置默认 key；示例脚本的开发 key 仅用于演示
MINI_APP_DEV_SIGNING_KEY=local-ddm-mvp-signing-key \
  ./tool/mini_app.sh build --host examples/mini_app_host

# 原始 DDM 实验使用独立 workspace，先按实验 README 执行 pub get
# 原始模块没有 .fmp，不需要签名 key
./tool/mini_app.sh build --workspace examples/ddm_experiments \
  --host host --flutter-root "$PWD/flutter"

# 本地开发仓库，可同时提供多个 App
./tool/mini_app.sh serve \
  --repository build/mini_apps/ddm_app/debug/repository --port 8088
```

其他构建参数：

- `--workspace <path>`：默认当前目录；wrapper 默认从仓库根目录运行。
- `--host <package path>`：build 必填，相对 workspace；不能指向未注册的目录。
- `--mode debug|release`：默认 debug；release 必须先安装匹配 Release DDM Engine。
- `--entrypoint <file>`、`--interface <file>`：覆盖宿主字段，仍为宿主 package 内相对路径。
- `--flutter-root <path>`：默认环境变量 `FLUTTER_ROOT` 或 workspace 的 `flutter/`；归档工具链使用 Flutter 目录旁的 `.flutter-source-revision` 校验，Git checkout 须匹配固定 revision。
- `--output <path>`：相对 workspace，必须位于 workspace 的 `build/` 下。默认 `build/mini_apps/<host package>/<mode>`。

`runMiniAppTool` 是与可执行文件共享的 Dart 命令入口。其余配置、编译和服务实现位于 `lib/src/`。

根 workspace 只构建 MiniApp 宿主及其模块；历史原始 DDM 示例在 `examples/ddm_experiments/` 维护独立 workspace。两个 workspace 通过普通 path dependency 复用 `dynamic_modules` 与 `host_api`。实验准备步骤见 [原始 DDM 实验](../../examples/ddm_experiments/README.md)。

## 产物与失败保护

```text
build/mini_apps/<host>/<mode>/
  build.json                 模块及产物、runtimeId、开发仓库初始版本
  host.dill
  modules/<package>.bytecode
  runtime_compatibility.txt   兼容性指纹输入
  runtime_id
  repository/                仅在有 mini_app 声明时生成
    packages/<appId>-<version>-<sha256>.fmp
    releases/<appId>.versions.json
```

每个 `.fmp` 包含 manifest schema 2、单个 main bytecode 和声明的 assets，并在写入仓库前重新验签。文件名包含内容哈希，避免不同 App 名/版本组合碰撞或可变 URL 被 immutable 缓存。

构建清单 `build.json` / `--dry-run` 使用 schema 2：`modules[].miniApp` 不再有 `initial`；`devRepository.initialVersions` 记录包含默认值在内的最终选择。`list` 只输出模块清单，不携带仓库策略。旧 schema 1 的本工具输出目录仍可安全重建；`.fmp` schema 2 和仓库 catalog schema 1 均不变。

runtimeId 绑定固定 Flutter/Dart revision、实际 Engine、平台 dill、host dill、dynamic interface、编译快照、package configuration、模式和 host API 版本。移动目录或更改 workspace 后应同时重建宿主和所有对应包，不复用旧 runtimeId。

编译和打包先写入临时目录；全部成功才替换最终目录。已有目录没有本工具 `build.json` 标识时拒绝覆盖，失败保留上一份成功产物。自定义输出不能是文件、符号链接或 workspace 外目录。同一输出目录不要并发构建。

## 开发仓库服务

仅监听 IPv4 loopback，动态读取所有 App 的生成目录，没有硬编码 App ID：

- `GET /health`
- `GET /releases/<appId>.json`：当前开发发布元数据，禁止缓存。
- `GET /packages/<catalog 中的包名>`：只提供 catalog 中引用的包。
- `POST /_admin/<appId>/active?version=<version>`：切换本地开发发布版本，不改变正在运行的 App 会话。

管理端点仅用于示例发布/回退；状态不持久化，重启恢复配置指定的初始版本。此服务不是生产发布控制面。HMAC 签名同样仅用于开发，不能用作不可信第三方代码的隔离或授权边界。

## 测试

根目录 `./tool/test.sh` 为主项目和实验 workspace 分别解析依赖，覆盖两边示例的静态分析，并运行本包的公开 `list/build` 命令测试。纯 Dart 包使用 `dart test`，依赖 Flutter 的包使用 `flutter test`。CLI 测试验证全部标记模块的发现、配置迁移与校验、开发仓库初始版本、真实编译新增模块、签名资源打包、旧清单重建和失败时保留旧产物；通过临时 workspace 链接已安装的固定工具链，不修改 Flutter 源码或缓存。测试前仍需按根 README 安装 DDM Engine。

完整真实 MiniApp 页面与在线/离线验收在 `examples/mini_app_host/tool/test_mini_app_mvp.sh`，不以 CLI 测试替代。
