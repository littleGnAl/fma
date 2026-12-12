# Examples

[MiniApp Example](mini_app_host/README.md) 启动后直接展示 Example A 首页：详情编辑与返回、跨 App 颜色选择、Example B 的共享计数组件与提供方页面。下载、加载、资源、导航和组件均接入真实 SDK；版本发布与离线验证由 server 和真实环境处理。

```bash
./examples/mini_app_host/tool/run_demo.sh
```

在仓库根目录运行；需要 [固定 DDM 工具链](../README.zh-CN.md#快速开始) 与可用 iOS Simulator。脚本构建、启动开发服务、发布基线并打开宿主，按 Ctrl-C 停止服务后可继续演示离线。

| 目录 | 职责 |
| --- | --- |
| [mini_app_host](mini_app_host/README.md) | SDK 接入、自动打开 Example A 与真实 DDM 验收编排 |
| `mini_apps/example_a_v1`、`example_a_v2` | 同一 Example A 的两个版本，分别编译为独立动态包 |
| `mini_apps/example_b` | Example B，提供颜色选择、组件详情与共享计数组件 |
| `mini_apps/example_shared` | 示例业务源码，普通 Dart 依赖，不是另一个动态模块 |
| [mini_app_material](mini_app_material/README.md) | 宿主与动态业务共用的 UI 白名单，属于示例的 UI 开放策略 |

运行管理、下载、缓存、导航、生命周期和共享组件机制由 `pkgs/mini_app_sdk/` 提供；公共协议、构建工具与服务端也在 `pkgs/` 按职责维护。示例只消费这些能力，保留业务 UI、接入配置、发布顺序和验收场景。

本仓库通过根 Dart workspace 组织示例，通用工具使用显式 `--host` 与 `--module` 输入，不要求同一 workspace。新增 demo 模块的选择放在示例脚本，通用 CLI 不维护 App 名单。构建、启动服务和发布仍是独立操作，`run_demo.sh` 只是把本示例的操作串起来。

详细操作、版本锁定与离线步骤见 [宿主 README](mini_app_host/README.md)。静态分析和包测试运行 `./tool/test.sh`；完整验收运行 `./examples/mini_app_host/tool/test_mini_app_mvp.sh`，后者已包含前者。历史 DDM 包体数据保留在 [研究报告](../docs/research/ddm-release-size-comparison.md)，不代表当前 demo 的包体。
