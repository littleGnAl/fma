# Examples

所有示例都是根 Dart workspace 的成员；复用的 SDK 与构建工具在 [pkgs](../pkgs/)。

- [mini_app_host](mini_app_host/README.md)：通过 MiniApp SDK 下载、验证、打开动态页面，挂载共享组件，并执行在线/离线模拟器验收。
- [mini_apps](mini_apps/)：hello v1/v2 的独立动态包；`hello_shared` 是普通 Dart 依赖，不是另一个动态模块。
- [host_api](host_api/)：仅供这些示例的 Flutter API facade 与原始 DDM 注册接口。
- [ddm_experiments](ddm_experiments/README.md)：独立原始 DDM 宿主，保留逻辑/Widget 模块和 Release 体积实验。

两类宿主使用各自 pubspec 的 `flutter_mini_app.host`，选择 `mini_apps` 或 `experiments` 组。MiniApp 宿主通过同级的 `dev_repository.initial_versions` 指定 hello 初始版本，不在模块中标记 `initial`。MiniApp 宿主不会打包实验 bytecode；原始实验宿主则从 Flutter assets 加载编译后的 bytecode。

先按 [根 README](../README.md) 准备固定工具链，再运行示例。模块发现与打包的完整声明见 [mini_app_tool](../pkgs/mini_app_tool/README.md)。
