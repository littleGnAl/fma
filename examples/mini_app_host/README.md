# MiniApp host example

通过 `MiniAppManager`、`MiniAppNavigator` 和 `MiniAppComponent` 接入 SDK。宿主不静态依赖 hello v1/v2，也不将其 bytecode 或 `.fmp` 放入 App assets。通用实现全部留在 SDK 内部，`lib/mini_app_mvp_app.dart` 只负责示例 UI、接入配置和验收编排。

## 手动运行

在仓库根目录先准备 [固定工具链](../../README.md#环境与验证)。第一终端：

```bash
export MINI_APP_DEV_SIGNING_KEY=local-ddm-mvp-signing-key
./tool/mini_app.sh build --host examples/mini_app_host
./tool/mini_app.sh serve --repository build/mini_apps/ddm_app/debug/repository
```

第二终端：

```bash
MINI_APP_BASE_URL=http://127.0.0.1:8088/ \
SIMULATOR_ID=<simulator-udid> \
  ./examples/mini_app_host/tool/build_ios_simulator.sh
```

默认示例开发 key 与第一终端相同；如修改，两个终端需设置相同的 `MINI_APP_DEV_SIGNING_KEY`。模拟器 App 生成在 `examples/mini_app_host/build/ios/iphonesimulator/Runner.app`。

该构建脚本调用通用 CLI，不维护模块列表。hello 的初始版本由 [宿主 pubspec](pubspec.yaml) 的 `flutter_mini_app.dev_repository.initial_versions.hello` 指定为 `1.0.0`，模块 pubspec 只声明产物。脚本从生成的 `repository/releases/hello.versions.json` 读取初始版本和另一个版本；只有示例验收流程知道 hello 具有两个版本，通用编译/打包工具不知道。

## 自动验收

```bash
SIMULATOR_ID=<simulator-udid> \
  ./examples/mini_app_host/tool/test_mini_app_mvp.sh
```

脚本运行静态分析、protocol/SDK/adapter 测试、真实模块编译与验签，检查宿主不内置下载包，然后启动模拟器验收：

- 首次 HTTP 下载并进入 `/home → /detail → back`。
- 动态共享组件及带 provider scope 的导航。
- v1 会话保持版本；发布 v2 后新会话使用 v2；开发回退后新会话恢复 v1。
- 关闭服务并重启宿主，从磁盘缓存离线打开。
- 校验 runtimeId 与兼容性描述及实际嵌入的 DDM Engine。

不传 `SIMULATOR_ID` 时优先选择已启动设备，否则选择可用设备。脚本会安装并启动该示例 App。

业务页面/组件由 App 工厂解析，不依赖 manifest 路由表。普通运行空闲保留五分钟，验收使用零空闲保留以覆盖新会话；`active` 管理按钮仅模拟开发侧发布，不由业务控制会话的版本晋升。

协议说明见 [MiniApp SDK](../../pkgs/mini_app_sdk/README.md)。构建工具的 HMAC key 和本地管理端点只用于开发，不能作为生产安全边界。
