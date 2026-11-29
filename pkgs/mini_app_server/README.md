# mini_app_server

独立的纯 Dart 开发服务，负责包下载、版本发布查询和发布/回退。与 CLI、SDK 通过 `mini_app_protocol` 的包及元数据协议对接，不依赖它们的实现。

## 启动

在仓库根目录准备依赖和构建包后运行：

```bash
./flutter/bin/cache/dart-sdk/bin/dart run pkgs/mini_app_server/bin/mini_app_server.dart \
  --repository examples/mini_app_host/build/mini_apps/debug/repository \
  --port 8088
```

`--repository` 必填，可使用绝对路径或相对当前目录的路径。服务从该目录的 `releases/*.versions.json` 导入所有 App 的包清单，并从 `packages/` 提供被清单引用的包；不读取 `build.json`，也不调用编译器。此目录导入方式用于当前本地示例。

`--port` 默认 `8088`，`0` 可用于分配临时端口。服务只监听 IPv4 loopback，启动后输出 `READY http://127.0.0.1:<port>/`。`--help` 显示选项。

## HTTP 接口

- `GET /health`：就绪检查。
- `GET /releases/<appId>.json`：返回 schema 1 的当前发布元数据，响应禁止缓存；未知或未发布的 App 返回 404。
- `GET /packages/<name>`：提供版本清单引用的包，响应允许 immutable 缓存；其他路径或指向仓库外的文件返回 404。
- `POST /_admin/<appId>/active?version=<version>`：发布或切换已有版本；未知 App 返回 404，未知版本返回 400，失败不修改发布状态。

```bash
curl -fsS -X POST 'http://127.0.0.1:8088/_admin/example_a/active?version=1.0.0'
```

所有 App 启动时均未发布。每个 App 的发布状态独立且只保存在内存，服务重启后需重新发布；旧清单中的 `initialActiveVersion` 不生效。发布不会改变已经存活的客户端会话。

该服务延续当前 MVP 的开发接口，不包含上传、持久化或生产后台能力。示例运行与在线/离线验收见 [宿主示例](https://github.com/littleGnAl/fma/blob/main/examples/mini_app_host/README.md)。

## 验证

在本 package 目录使用仓库固定 Dart 执行 `dart test`，或在根目录运行 `./tool/test.sh`。服务测试通过独立命令入口和 HTTP 接口验证发布、回退、重启、下载与路径限制。
