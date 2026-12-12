# 文档索引

接入时请先看[快速开始](../README.zh-CN.md#快速开始)、[工具链与缓存恢复](toolchain.md)和[术语表](glossary.md)。

| 需要完成的任务 | 入口 |
| --- | --- |
| 接入宿主、实现小程序或共享组件 | [MiniApp SDK](../pkgs/mini_app_sdk/README.md) |
| 声明模块、构建和签名 | [构建工具](../pkgs/mini_app_tool/README.md) |
| 核对签名包和分发字段 | [公共协议](../pkgs/mini_app_protocol/README.md) |
| 启动服务、切换或回退版本 | [开发服务](../pkgs/mini_app_server/README.md) |
| 验证真实 DDM 页面和离线缓存 | [宿主示例](../examples/mini_app_host/README.md) |

## 历史调研与设计记录

以下文档保留各自调研时的实验、提案和结论。现行 API、可执行命令和支持范围以上表中的文档为准。

- Flutter 实验涵盖 [DDM 产物与编译参数](research/flutter-ddm-artifacts.md)、[历史 Release 包体测量](research/ddm-release-size-comparison.md)。
- 框架设计涵盖[方案与演进](research/flutter-ddm-mini-app-framework-design.md)、[SDK 契约草案](research/mini-app-sdk-contract-draft.md)、[与主流小程序的差异](research/flutter-ddm-vs-mainstream-mini-app-gaps.md)。
- 运行时调研涵盖[动态下发与按需下载](research/mini-app-runtime-research.md)、[官方资料来源](research/mini-app-runtime-official-sources.md)、[App 复用与生命周期](research/mini-app-runtime-reuse-lifecycle-alignment.md)。
- 页面与组件调研涵盖[路由定义](research/mainstream-mini-app-routing.md)、[页面打开流程](research/mini-app-page-opening-flow.md)、[导航契约](research/mini-app-navigator-industry-contracts.md)、[跨应用 UI 复用](research/mini-app-cross-app-ui-reuse.md)。
