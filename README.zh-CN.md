# Flutter MiniApp (FMA)

[English](README.md) · [SDK 接入](pkgs/mini_app_sdk/README.md) · [示例](examples/README.md) · [参与贡献](CONTRIBUTING.md)

Flutter MiniApp 让宿主按需打开独立发布的小程序页面，也可以在当前页面嵌入另一个小程序的组件。宿主通过 Dart Dynamic Modules（DDM）加载签名的 `.fma` 包，包内包含字节码和资源。

**项目处于实验阶段。** 当前示例使用固定版本的 Flutter Engine，面向 iOS 模拟器。动态代码和宿主在同一个 Dart isolate 中运行，共享宿主权限。只加载可信的第一方代码。示例的 HMAC 密钥和本地发布服务仅供开发使用。

## 快速开始

运行示例需要 macOS、Xcode 和已安装的 iOS 模拟器。Linux x64 可执行静态分析、包测试和示例模块编译。两种环境均需 Bash、Git、curl、unzip 和 shasum。

```bash
git clone https://github.com/littleGnAl/fma.git
cd fma
./tool/setup.sh
./tool/test.sh
```

安装脚本会将[固定版本的 Flutter](.flutter-source-revision) 下载到 `flutter/`，校验 Debug DDM 压缩包并解析工作区依赖。macOS 下脚本会备份并替换该 Flutter 目录内的 iOS Debug Engine。请使用项目专用的 Flutter 目录。若已设置 `FLUTTER_ROOT`，先查看[工具链说明](docs/toolchain.md)。

### 在 macOS 运行示例

```bash
./examples/mini_app_host/tool/run_demo.sh
```

宿主启动后自动进入 Example A。你可以编辑详情并返回、跳到 Example B 选择颜色，或直接在 A 的页面操作 B 提供的计数组件。下载期间保持终端运行。两个小程序都成功打开后，按 Ctrl-C 停止服务，重启宿主即可验证离线缓存。指定模拟器、发布版本和回退的步骤见[宿主示例](examples/mini_app_host/README.md)。

### 在 Linux 或 macOS 预览构建

```bash
./tool/mini_app.sh build --host examples/mini_app_host \
  --module examples/mini_apps/example_a_v1 \
  --module examples/mini_apps/example_a_v2 \
  --module examples/mini_apps/example_b \
  --dry-run
```

输出的 JSON 列出选中的模块、产物目录和依赖准备命令。设置 `MINI_APP_DEV_SIGNING_KEY` 并移除 `--dry-run` 即可编译。默认产物位于 `<宿主工程>/build/mini_apps/debug/`。服务启动时所有版本都未发布，按[分步构建与启动服务](examples/mini_app_host/README.md#分步构建与启动服务)选择可供新会话使用的版本。

## 工作原理

1. [构建工具](pkgs/mini_app_tool/README.md)读取宿主与所选模块的 `pubspec.yaml` 中的 `flutter_mini_app` 配置，编译宿主 kernel 和模块字节码，为声明了 `mini_app` 的模块生成签名包与版本清单。
2. [开发服务](pkgs/mini_app_server/README.md)提供当前已发布版本的元数据和包文件。切换版本后，已运行的会话继续使用原版本。
3. [SDK](pkgs/mini_app_sdk/README.md)校验签名、包身份和运行时兼容性，再加载代码。页面或组件首次成功显示后，SDK 记录健康版本，供离线时在缓存仍然可用的情况下回退。

在宿主 Navigator 上方安装 `MiniAppHost` 后，业务页面可以打开另一个小程序并等待返回值。下面的调用会打开 [Example B 的颜色选择页](examples/mini_apps/example_shared/lib/example_b.dart)。

```dart
final color = await MiniAppNavigator.of(context).push<String>(
  '/home',
  appId: 'example_b',
);
```

## 目录

| 路径 | 职责 |
| --- | --- |
| [pkgs/mini_app_sdk](pkgs/mini_app_sdk/README.md) | 宿主接入、导航、共享组件与会话生命周期 |
| [pkgs/mini_app_protocol](pkgs/mini_app_protocol/README.md) | 包格式、签名、分发元数据与宿主 API 版本 |
| [pkgs/mini_app_tool](pkgs/mini_app_tool/README.md) | 构建命令与 DDM 工具链校验 |
| [pkgs/mini_app_server](pkgs/mini_app_server/README.md) | 本地发布与下载服务 |
| [pkgs/dynamic_modules](pkgs/dynamic_modules/README.md) | 与指定 Dart SDK 对应的上游加载器 |
| [examples](examples/README.md) | iOS 宿主、动态业务模块与共享 UI 导出 |
| [tool](tool/) | 环境安装、仓库检查与 Flutter 命令包装器 |
| [docs](docs/README.md) | 工具链、术语表与历史调研 |

单包测试、模拟器完整验收和接口修改注意事项见[贡献指南](CONTRIBUTING.md)。

## 许可证

[MIT](LICENSE) © 2026 Littlegnal。仓库内的 Dart 加载器保留[上游 BSD 许可](pkgs/dynamic_modules/LICENSE)。
