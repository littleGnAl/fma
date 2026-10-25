# Examples

MiniApp 宿主和 hello 模块属于根 Dart workspace；原始 DDM 实验使用自己的 workspace。这是本仓库的依赖组织方式，构建工具只接收显式的 `--host` 和 `--module` 工程目录，不要求 workspace。复用的 SDK 与构建工具在 [pkgs](../pkgs/)。

- [mini_app_host](mini_app_host/README.md)：通过 MiniApp SDK 下载、验证、打开动态页面，挂载共享组件，并执行在线/离线模拟器验收。
- [mini_apps](mini_apps/)：hello v1/v2 的独立动态包；`hello_shared` 是普通 Dart 依赖，不是另一个动态模块。
- [host_api](host_api/)：通过普通 path dependency 复用的 Flutter API facade 与原始 DDM 注册接口。
- [ddm_experiments](ddm_experiments/README.md)：独立 workspace，保留原始 DDM 宿主、逻辑/Widget 模块和 Release 体积实验。

模块只声明自己的产物，工具自动准备依赖，再构建本次显式传入的模块。MiniApp 示例通过脚本或本地管理端点显式发布 hello 版本，服务启动时不自动发布。原始实验宿主从 Flutter assets 加载指定模块的 bytecode。`host_api` 与 `pkgs/dynamic_modules` 作为普通 path dependency 供两边使用。

先按 [根 README](../README.md) 准备固定工具链，再运行示例。工程输入与打包的完整声明见 [mini_app_tool](../pkgs/mini_app_tool/README.md)。
