# Flutter Dart Dynamic Modules demo

This workspace builds three packages as dynamic-module bytecode, bundles them
as Flutter assets, and creates an unsigned iOS Simulator app using the matching
DDM-enabled Flutter engine. Two modules call a host API; the third defines a
Flutter `StatelessWidget` class in bytecode and returns its instance to the host
Widget tree.

## Layout

- `app`: Flutter host and bytecode loader UI.
- `packages/host_api`: interface shared by the host and modules.
- `packages/feature_hello`: first bytecode module.
- `packages/feature_math`: second bytecode module.
- `packages/feature_widget`: bytecode-defined Flutter Widget module.
- `packages/dynamic_modules`: loader API vendored from the pinned Dart SDK.
- `dynamic_interface.yaml`: APIs retained and exposed by the host.
- `tool/build_bytecode.sh`: host kernel and module bytecode compiler.
- `tool/build_ios_simulator.sh`: complete simulator build.

## Build

From the repository root:

```bash
./use_ios_ddm.sh apply
./ddm_demo/tool/build_ios_simulator.sh
```

The output app is:

```text
ddm_demo/app/build/ios/iphonesimulator/Runner.app
```

Install it into a booted simulator with:

```bash
xcrun simctl install booted \
  ddm_demo/app/build/ios/iphonesimulator/Runner.app
```

Alternatively, provide a simulator ID to build, boot, install, and launch in
one command:

```bash
SIMULATOR_ID=<simulator-udid> \
  ./ddm_demo/tool/build_ios_simulator.sh
```

The build script verifies that all bytecode files were bundled unchanged and
that the Flutter.framework UUIDs in `Runner.app` match the active DDM engine.

## Dynamic Flutter Widget

`feature_widget` imports `package:flutter/widgets.dart`, defines
`DynamicHelloWidget extends StatelessWidget`, and overrides `build`. Its
annotated entry point returns a `DynamicHelloWidget` instance. The host accepts
the returned value as a `Widget` and inserts it into its existing Widget tree.

The dynamic interface exposes the complete public `package:flutter/material.dart`
surface as callable and usable as types. Since `material.dart` also exports
`widgets.dart`, separate callable/type entries for `Text`, `Widget`,
`BuildContext`, and `StatelessWidget` are unnecessary.

- The complete Material library is callable and can be used as types.
- `StatelessWidget` is additionally extendable.
- `StatelessWidget.build` can be overridden.

This is intentionally a broad host contract: it retains substantially more
Flutter framework code than exposing individual classes and members. APIs that
are not exported by `material.dart` still require their own dynamic-interface
entries.

## Compiler target and Flutter Tool forwarding

The standalone Dart SDK example uses `--target vm` together with
`vm_platform.dill`. This demo is a Flutter host instead: Flutter Tool compiles
the app with its `flutter` target and a Flutter-patched platform dill. The host
kernel and both bytecode modules therefore use `--target flutter` and the same
`flutter_patched_sdk/platform_strong.dill`, so their compiler model matches the
actual iOS app build.

Flutter Tool does not provide a dedicated bytecode-module build target. It does,
however, forward front-end arguments. The simulator script passes
`--dynamic-interface` into the normal host build with:

```text
--extra-front-end-options=--dynamic-interface=<path>
```

The bytecode modules themselves are produced separately by
`tool/build_bytecode.sh` with the pinned `dart2bytecode` snapshot.

The Flutter source was downloaded as a GitHub archive, so its locally created
Git history reports `0.0.0-unknown`. The template `flutter_test` dependency was
removed because it applies a minimum Flutter version check; this does not
affect the runtime app or bytecode compiler versions, which remain pinned by
the engine and Dart SDK revisions.
