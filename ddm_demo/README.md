# Flutter Dart Dynamic Modules demo

This workspace builds two Dart packages as dynamic-module bytecode, bundles
them as Flutter assets, and creates an unsigned iOS Simulator app using the
matching DDM-enabled Flutter engine.

## Layout

- `app`: Flutter host and bytecode loader UI.
- `packages/host_api`: interface shared by the host and modules.
- `packages/feature_hello`: first bytecode module.
- `packages/feature_math`: second bytecode module.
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

The build script verifies that both bytecode files were bundled unchanged and
that the Flutter.framework UUIDs in `Runner.app` match the active DDM engine.

The Flutter source was downloaded as a GitHub archive, so its locally created
Git history reports `0.0.0-unknown`. The template `flutter_test` dependency was
removed because it applies a minimum Flutter version check; this does not
affect the runtime app or bytecode compiler versions, which remain pinned by
the engine and Dart SDK revisions.
