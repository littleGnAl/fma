# MiniApp host example

通过 `MiniAppManager`、`MiniAppNavigator` 和 `MiniAppComponent` 接入 SDK。宿主不静态依赖 hello v1/v2，也不将其 bytecode 或 `.fmp` 放入 App assets。通用实现全部留在 SDK 内部，`lib/mini_app_mvp_app.dart` 只负责示例 UI、接入配置和验收编排。

## 手动运行

在仓库根目录先准备 [固定工具链](../../README.md#环境与验证)。第一终端：

```bash
export MINI_APP_DEV_SIGNING_KEY=local-ddm-mvp-signing-key
./tool/mini_app.sh build --host examples/mini_app_host \
  --module examples/mini_apps/hello_v1 --module examples/mini_apps/hello_v2
./tool/mini_app.sh serve \
  --repository examples/mini_app_host/build/mini_apps/debug/repository
```

第二终端：

```bash
curl -fsS -X POST 'http://127.0.0.1:8088/_admin/hello/active?version=1.0.0'

MINI_APP_BASE_URL=http://127.0.0.1:8088/ \
SKIP_DDM_BYTECODE_BUILD=true \
SIMULATOR_ID=<simulator-udid> \
  ./examples/mini_app_host/tool/build_ios_simulator.sh
```

第二终端复用第一终端已构建并发布的包。默认示例开发 key 与第一终端相同；如修改，两个终端需设置相同的 `MINI_APP_DEV_SIGNING_KEY`。模拟器 App 生成在 `examples/mini_app_host/build/ios/iphonesimulator/Runner.app`。

本地服务启动时所有 App 都未发布，查询发布元数据会返回 404；上面的 POST 显式发布 hello `1.0.0`。服务重启后需重新发布，也可通过同一端点切换到 `2.0.0` 或回退到 `1.0.0`。

构建工具自动执行宿主和模块工程的 `pub get`，只编译命令显式指定的模块，再生成包与版本清单，不选择发布版本。示例脚本从 `examples/mini_app_host/build/mini_apps/debug/build.json` 读取两个测试包的版本，版本值仍来自各自 pubspec。只有示例流程知道这两个测试包及其发布顺序，通用工具不包含测试包名单。

## 自动验收

```bash
SIMULATOR_ID=<simulator-udid> \
  ./examples/mini_app_host/tool/test_mini_app_mvp.sh
```

脚本运行静态分析、protocol/SDK/adapter 测试、真实模块编译与验签，检查宿主不内置下载包，然后启动模拟器验收：

- 首次 HTTP 下载并进入 `/home → /detail → back`。
- 确认服务启动后未发布，再由脚本显式发布 v1。
- 动态共享组件及带 provider scope 的导航。
- v1 会话保持版本；发布 v2 后新会话使用 v2；开发回退后新会话恢复 v1。
- 关闭服务并重启宿主，从磁盘缓存离线打开。
- 校验 runtimeId 与兼容性描述及实际嵌入的 DDM Engine。

不传 `SIMULATOR_ID` 时优先选择已启动设备，否则选择可用设备。脚本会安装并启动该示例 App。

业务页面/组件由 App 工厂解析，不依赖 manifest 路由表。普通运行空闲保留五分钟，验收使用零空闲保留以覆盖新会话；`active` 管理按钮仅模拟开发侧发布，不由业务控制会话的版本晋升。

协议说明见 [MiniApp SDK](../../pkgs/mini_app_sdk/README.md)。构建工具的 HMAC key 和本地管理端点只用于开发，不能作为生产安全边界。
