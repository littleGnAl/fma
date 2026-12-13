# Documentation

Start with the [quick start](../README.md#quick-start), [toolchain setup and recovery](toolchain.md)
and [glossary](glossary.md).

| Task | Guide |
| --- | --- |
| Integrate a host, implement an app or embed a component | [MiniApp SDK](../pkgs/mini_app_sdk/README.md) |
| Declare modules, compile bytecode and sign packages | [Build tool](../pkgs/mini_app_tool/README.md) |
| Check package and release metadata | [Protocol](../pkgs/mini_app_protocol/README.md) |
| Serve packages, publish versions or roll back | [Development server](../pkgs/mini_app_server/README.md) |
| Test DDM pages and offline restarts | [Example host](../examples/mini_app_host/README.md) |

## Research and design history

These notes describe experiments, proposals and observations at the time of
each study. Use the guides above for the current APIs, commands and support
boundaries.

- **Flutter experiments** — [DDM artifacts and compiler flags](research/flutter-ddm-artifacts.md), [historical release size measurements](research/ddm-release-size-comparison.md)
- **Design** — [framework evolution](research/flutter-ddm-mini-app-framework-design.md), [SDK contract draft](research/mini-app-sdk-contract-draft.md), [comparison with established platforms](research/flutter-ddm-vs-mainstream-mini-app-gaps.md)
- **Runtime** — [distribution and on-demand loading](research/mini-app-runtime-research.md), [primary sources](research/mini-app-runtime-official-sources.md), [session reuse and lifecycle](research/mini-app-runtime-reuse-lifecycle-alignment.md)
- **Pages and components** — [route declarations](research/mainstream-mini-app-routing.md), [opening a page](research/mini-app-page-opening-flow.md), [navigation contracts](research/mini-app-navigator-industry-contracts.md), [sharing UI across apps](research/mini-app-cross-app-ui-reuse.md)
