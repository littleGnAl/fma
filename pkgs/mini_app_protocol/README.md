# mini_app_protocol

SDK、构建工具和独立服务端共用的纯 Dart 协议包，不依赖 Flutter UI。

- `.fma` 使用 manifest schema 2，包含 bytecode、资源和签名；提供打包、验签与完整性校验。
- `miniAppHostApiVersion` 是共享的 host API 协议版本，当前为 `2`。构建工具自动写入 manifest 和 runtimeId，SDK 按相同版本校验，宿主 pubspec 无需声明该字段。
- `MiniAppPackageMetadata` 描述版本、buildId、runtimeId、包 URL、SHA-256 和大小。
- `MiniAppVersionCatalog` 使用 schema 1，描述一个 App 的全部版本，供本地示例导入包；不包含发布选择。
- `MiniAppReleaseMetadata` 使用 schema 1，描述服务端选择的 active 版本，供 SDK 查询和下载。

包协议、分发元数据 schema 和 host API 版本各自表达不同约束。版本清单不因排序、默认值或旧 `initialActiveVersion` 字段自动发布。

CLI 只负责构建打包；服务端维护发布状态与 HTTP 行为。运行说明见 [构建工具](https://github.com/littleGnAl/fma/blob/main/pkgs/mini_app_tool/README.md)、[服务端](https://github.com/littleGnAl/fma/blob/main/pkgs/mini_app_server/README.md)和 [SDK](https://github.com/littleGnAl/fma/blob/main/pkgs/mini_app_sdk/README.md)。
