# MiniApp Material exports

MiniApp 示例专用的 Material 白名单导出包，通过普通 path dependency 供示例宿主、Example A 与 Example B 动态包共享。

`lib/mini_app_material.dart` 使用 Dart `show` 导出当前页面和组件所需的 Flutter 类型，宿主的 `dynamic_interface_mini_app.yaml` 使用相同的 library URI：

```dart
import 'package:mini_app_material/mini_app_material.dart';
```

导出范围仅包含当前示例使用的类型，随演示页面和组件按需调整。这是示例宿主的 Flutter API 开放策略；MiniApp 的 App、页面、组件和导航协议由 `mini_app_sdk` 提供。

修改导出面或 library URI 后，按现有构建流程重新生成宿主和动态包，使用匹配的 runtimeId。接入和验收见 [MiniApp 宿主示例](../mini_app_host/README.md)。
