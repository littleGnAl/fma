# MiniApp Example

一个接入真实 Flutter DDM SDK 的功能示例。启动后自动准备 Example A（`example_a`）并进入首页，页面内容来自服务端下载的 `.fma`。首页直接展示详情返回、跨 App 选择颜色和 Example B（`example_b`）提供的共享计数组件。宿主不静态依赖业务 App，也不内置它们的 bytecode 或 `.fma`。

## 启动

需要 macOS、Xcode / iOS Simulator 和仓库的固定 DDM 工具链，环境准备见 [根 README](../../README.zh-CN.md#快速开始)。在仓库根目录运行：

```bash
./examples/mini_app_host/tool/run_demo.sh
```

脚本构建 Example A v1/v2 和 Example B，启动独立开发服务，发布 Example A v1 与 Example B，再构建、安装并打开宿主。未指定模拟器时优先选择已启动设备，否则选择可用设备。终端会输出 Simulator ID；保持终端运行以提供真实下载服务。

可以指定模拟器和服务端口：

```bash
SIMULATOR_ID=<simulator-udid> MINI_APP_DEMO_PORT=8088 \
  ./examples/mini_app_host/tool/run_demo.sh
```

端口被占用时脚本报错，不会接管或终止已有服务。按 Ctrl-C 只停止本次启动的服务，保留模拟器中的 App，便于继续离线验证。重新运行脚本会重新发布基线版本。

## 页面与 SDK 能力

| 操作 | 真实行为 |
| --- | --- |
| 启动 App | 宿主通过 `MiniAppNavigator` 打开 Example A；SDK 完成查询版本、下载、校验、缓存、DDM 加载和页面创建，准备期间展示 splash |
| 打开详情 | Example A 内部导航，传入已有内容；编辑并确认后通过 `pop` 返回字符串，首页显示结果 |
| 去 Example B 选择颜色 | 指定 `appId: 'example_b'` 打开 Example B，选择颜色后返回首页；取消不会覆盖原结果 |
| 操作共享组件 | `MiniAppComponent` 加载 Example B 的计数组件，计数由组件自身维护 |
| 打开 Example B 的组件详情 | 组件通过自身上下文导航到提供方页面，返回后保留组件计数 |
| 查看详情中的资源 | 从当前动态包的 `MiniAppScope.assets` 读取 `message.txt` |

页面名称统一使用“Example A”“Example B”。版本、会话标识与开发控制不进入功能展示界面。Example A 保留 `example_a` 的 `1.0.0` 和 `2.0.0` 两个动态包，Example B 为 `example_b` 的 `1.0.0`，用来验证实际版本选择和缓存行为。

业务 UI 位于 `examples/`，Material 开放类型由 [mini_app_material](../mini_app_material/README.md) 定义，`dynamic_interface_mini_app.yaml` 是宿主的开放策略。通用下载、加载、导航、生命周期、缓存和组件引用管理由 SDK 提供。

## 版本发布与回退

版本发布由独立 server 处理，App 内没有发布按钮、模拟网络状态或模拟重启。启动 `run_demo.sh` 后，在另一终端切换 Example A 的发布版本：

```bash
curl -fsS -X POST 'http://127.0.0.1:8088/_admin/example_a/active?version=2.0.0'
```

已运行的页面保持当前会话版本。用脚本输出的 Simulator ID 终止并重新打开真实宿主，新的会话选择当前发布版本：

```bash
xcrun simctl terminate <simulator-udid> dev.flutter.ddm.ddmApp
xcrun simctl launch <simulator-udid> dev.flutter.ddm.ddmApp
```

回退同样由 server 发布 `example_a` 的 `1.0.0`，随后重启宿主：

```bash
curl -fsS -X POST 'http://127.0.0.1:8088/_admin/example_a/active?version=1.0.0'
```

端口应与 `MINI_APP_DEMO_PORT` 一致。包版本来自模块 pubspec；以上命令使用仓库当前示例版本。共享组件的提供方版本在使用方作用域内锁定，发布不会替换正在显示的组件。

## 真实离线验证

1. 在线启动 App，等待首页及 Example B 的计数组件显示；打开详情和颜色选择页，确认包和页面实际可用。
2. 在运行 `run_demo.sh` 的终端按 Ctrl-C，停止真实服务。
3. 使用上面的 `simctl terminate` / `simctl launch` 命令重启真实宿主。
4. 再次操作页面与组件，验证 SDK 从健康版本记录及本地包缓存打开已体验的小程序。

没有成功打开过的小程序不保证离线可用。缓存使用应用临时目录，可能被系统清理，不承诺永久离线可用。交互中的加载状态来自 SDK，业务页面没有定时器模拟下载、版本切换或离线恢复。

## 分步构建与启动服务

`run_demo.sh` 是本示例的编排脚本，构建工具与发布服务仍可独立运行：

```bash
export MINI_APP_DEV_SIGNING_KEY=local-ddm-mvp-signing-key
./tool/mini_app.sh build --host examples/mini_app_host \
  --module examples/mini_apps/example_a_v1 \
  --module examples/mini_apps/example_a_v2 \
  --module examples/mini_apps/example_b
./flutter/bin/cache/dart-sdk/bin/dart run pkgs/mini_app_server/bin/mini_app_server.dart \
  --repository examples/mini_app_host/build/mini_apps/debug/repository
```

另一终端发布两个 App，再构建并启动宿主：

```bash
curl -fsS -X POST 'http://127.0.0.1:8088/_admin/example_a/active?version=1.0.0'
curl -fsS -X POST 'http://127.0.0.1:8088/_admin/example_b/active?version=1.0.0'
MINI_APP_BASE_URL=http://127.0.0.1:8088/ \
SKIP_DDM_BYTECODE_BUILD=true SIMULATOR_ID=<simulator-udid> \
  ./examples/mini_app_host/tool/build_ios_simulator.sh
```

打包工具与宿主使用相同的开发 key，服务端不需要签名密钥。服务启动时所有 App 都未发布，发布状态只在内存中保存，重启后需重新发布。服务运行期间重新构建会替换产物目录，需重新启动服务并发布。

服务接口见 [mini_app_server](../../pkgs/mini_app_server/README.md)。CLI 只负责构建打包，不提供服务或发布命令。只有示例脚本知道 Example A v1/v2 与 Example B 的演示组合。

## 自动验收

完整验收包含静态分析、package 测试、真实 DDM 构建及在线/离线模拟器流程，不需要先单独运行 `tool/test.sh`：

```bash
SIMULATOR_ID=<simulator-udid> \
  ./examples/mini_app_host/tool/test_mini_app_mvp.sh
```

脚本在 server 侧依次发布 v1、v2、回退 v1，每次重启同一宿主，最后真正停止服务并再次重启。每阶段验证真实动态页面的详情结果、跨 App 颜色结果、共享组件与提供方导航，以及代码标记和包内资源。会话版本锁定继续由 SDK 测试验证。

自动验收通过 `MINI_APP_AUTORUN_SMOKE` 开启操作驱动，脚本在每次启动前将阶段期望值写入模拟器 App 数据目录的 `tmp/mini_app_smoke.json`；它调用真实 SDK 和页面，宿主不会请求 server 的发布接口。手动启动不启用验收驱动。

脚本还检查宿主未内置 `.fma`/bytecode、runtimeId 与兼容性描述一致、实际嵌入的 Engine 匹配 DDM 工具链。SDK 接入只使用公开接口，HMAC key 与本地发布端点仅用于开发。
