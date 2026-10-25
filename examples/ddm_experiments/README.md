# Raw DDM experiments

保留最初的两个逻辑模块、动态 StatelessWidget / StatefulWidget，以及静态链接与 DDM 的 Release 体积对比。实验使用独立的 `host/`，不会改变 MiniApp SDK 宿主的依赖或 assets。

`feature_hello`、`feature_math` 和 `feature_widget` 通过各自 pubspec 中的 `flutter_mini_app.module.group: experiments` 参与构建。新动态实验模块只需注册为 workspace 成员并添加同组标记，工具和动态加载入口都不枚举模块名。静态基线 `host/lib/main_static.dart` 刻意显式导入对应业务，调整被对比的业务时需同步静态基线。

## 构建与运行

以下命令从仓库根目录运行：

```bash
./tool/use_ios_ddm.sh apply
./tool/mini_app.sh build --host examples/ddm_experiments/host
cp build/mini_apps/ddm_experiments_host/debug/modules/*.bytecode \
  examples/ddm_experiments/host/assets/ddm/

cd examples/ddm_experiments/host
../../../tool/use_ios_ddm.sh flutter build ios --simulator --debug \
  --extra-front-end-options=--dynamic-interface="$PWD/dynamic_interface_material_no_icons.yaml"
```

可安装生成的 `host/build/ios/iphonesimulator/Runner.app` 并点击 Load dynamic modules。动态入口读取 Flutter AssetManifest，加载 `assets/ddm/` 下的所有 bytecode。删除实验模块标记后，也应移除该示例 assets 目录中对应的旧生成文件。

## Dynamic interface

默认 `dynamic_interface_material_no_icons.yaml` 通过 `host_api` facade 暴露除 Icons 以外的 Material API。还保留：

- `dynamic_interface.yaml`：整个 Material 导出面。
- `dynamic_interface_material_used_types.yaml`：以 Dart show 限定使用的 Material 类型。
- `dynamic_interface_narrow.yaml`：精确到当前使用的类/成员。

编译器与 Flutter 宿主必须使用匹配的 interface。切换时对通用 CLI 传 `--interface <宿主内文件名>`，对 Flutter 构建传同一文件的绝对路径。

已有实验结论：模块可定义自己的 Widget/State，按钮可执行 bytecode 并调用 setState；扩大 interface 会增加静态保留代码。Material 的动态 receiver 调用与普通静态调用/继承是不同能力。详细背景保留在根目录 [DDM 调研](../../flutter_ddm_artifacts.md)，本次整理不重新验证所有实验结论。

## Release 体积对比

需要匹配的 `ios-release-ddm-artifacts.zip`，然后运行：

```bash
./examples/ddm_experiments/compare_release_size.sh
```

脚本保留标准 Engine 静态基线、DDM control、完整 Material、no-Icons、used-types 和 narrow 六组比较。每次需要 bytecode 时均通过通用工具发现 `experiments` 组；脚本不再决定编译哪个模块。

产物在根目录 `build/size_comparison/`，包括各组 Runner.app、未签名 IPA、results.csv 和 report.md。脚本会重建这些生成产物并在退出时恢复原先的 Release Engine 状态。

[历史测量结果](release_size_comparison.md) 保留原值，不代表目录迁移后的重新测量。
