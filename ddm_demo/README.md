# Flutter Dart Dynamic Modules demo

This workspace builds three packages as dynamic-module bytecode, bundles them
as Flutter assets, and creates an unsigned iOS Simulator app using the matching
DDM-enabled Flutter engine. Two modules call a host API; the third defines a
stateful Flutter Material Widget in bytecode and returns it to the host Widget
tree.

## Layout

- `app`: Flutter host and bytecode loader UI.
- `packages/host_api`: interface shared by the host and modules.
- `packages/feature_hello`: first bytecode module.
- `packages/feature_math`: second bytecode module.
- `packages/feature_widget`: bytecode-defined Flutter Widget module.
- `packages/dynamic_modules`: loader API vendored from the pinned Dart SDK.
- `dynamic_interface.yaml`: APIs retained and exposed by the host.
- `dynamic_interface_material_no_icons.yaml`: complete Material exports through
  a facade that hides `Icons`.
- `dynamic_interface_material_used_types.yaml`: a library-level interface
  through a facade that only shows the Material types used by the module.
- `dynamic_interface_narrow.yaml`: only the Material classes and members used
  by the current Widget module.
- `tool/build_bytecode.sh`: host kernel and module bytecode compiler.
- `tool/build_ios_simulator.sh`: complete simulator build.
- `tool/compare_release_size.sh`: static-versus-DDM iOS Release size experiment.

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

`feature_widget` imports a facade that re-exports
`package:flutter/material.dart` with `Icons` hidden and defines both
`DynamicStatelessCard extends StatelessWidget` and
`DynamicCounterCard extends StatefulWidget` with its own `State`. Its annotated
entry point returns a Widget tree containing both components, which the host
inserts into the existing Widget tree. Pressing the module-defined button
invokes bytecode code and calls `setState`, proving that the dynamically loaded
State lifecycle remains active.

The dynamic interface exposes the complete public `package:flutter/material.dart`
surface at library granularity. Since `material.dart` also exports
`widgets.dart`, no individual Flutter class or member entries are needed.

- Public Material APIs are callable through statically resolved invocations.
- Public Material classes can be used as types.
- The complete Material library is extendable and its instance members can be
  overridden, enabling custom `StatelessWidget`, `StatefulWidget`, and `State`
  implementations without listing those classes individually.

This is intentionally a broad host contract: it retains substantially more
Flutter framework code than exposing individual classes and members. APIs that
are not exported by `material.dart` still require their own library-level
dynamic-interface entries.

The current DDM compiler cannot mark the Material umbrella library as
`dynamically-callable`: Material exports classes such as `WidgetStateMapper`
that inherit `noSuchMethod`, and dynamically exposing that class is rejected.
Here, "dynamically callable" specifically means Dart calls through a `dynamic`
receiver; it is separate from loading a DDM bytecode module. It does not prevent
library-wide direct calls, inheritance, overrides, or custom Widget and State
subclasses.

## Compiler target and Flutter Tool forwarding

The standalone Dart SDK example uses `--target vm` together with
`vm_platform.dill`. This demo is a Flutter host instead: Flutter Tool compiles
the app with its `flutter` target and a Flutter-patched platform dill. The host
kernel and all bytecode modules therefore use `--target flutter` and the same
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

## iOS Release size comparison

Download the matching Release DDM artifact, then run the comparison:

```bash
curl -L \
  -o ios-release-ddm-artifacts.zip \
  https://storage.googleapis.com/flutter_infra_release/flutter/ca65e673b81f382debd360b837c0359597995119/ios-release-ddm/artifacts.zip

./ddm_demo/tool/compare_release_size.sh
```

The script builds six unsigned arm64 Release apps:

1. A standard Engine app with all three features linked statically and no
   bytecode assets.
2. A size-only DDM control with the DDM Engine and bytecode but no dynamic
   interface.
3. The functional DDM app with the DDM Engine, bytecode, and dynamic interface.
4. The functional DDM app with every Material export except `Icons`, without a
   class/member allowlist.
5. A library-level DDM interface through a facade that only `show`s the Material
   types used by `feature_widget`, exposing all members of those types.
6. The same functional DDM app with the narrow class/member interface.

The control and functional builds keep the Engine, host source, loader, and
bytecode constant. Their difference isolates code and assets retained by the
dynamic interface. The script restores the original Release Engine cache on
exit and writes raw byte counts plus a Markdown report under
`build/size_comparison`. The broad-versus-no-Icons comparison isolates the
cost of retaining `Icons`; the used-type facade measures a class-level
allowlist expressed as a Dart export; and broad-versus-narrow shows the
remaining framework tree-shaking available with a precise member allowlist. The
checked-in result from this revision is in
[`release_size_comparison.md`](release_size_comparison.md).

To build and run the Simulator app with the narrow interface:

```bash
DYNAMIC_INTERFACE="$PWD/ddm_demo/dynamic_interface_narrow.yaml" \
  ./ddm_demo/tool/build_ios_simulator.sh
```

The whole-library interface remains the default because it permits future
modules to use any public Material API. The narrow interface must be updated
whenever a module starts using another host API.

To keep the complete Material API automatically synchronized while excluding
the icon constant catalog, use:

```bash
DYNAMIC_INTERFACE="$PWD/ddm_demo/dynamic_interface_material_no_icons.yaml" \
  ./ddm_demo/tool/build_ios_simulator.sh
```

To expose only the currently used Material types while keeping the YAML at
library granularity, use:

```bash
DYNAMIC_INTERFACE="$PWD/ddm_demo/dynamic_interface_material_used_types.yaml" \
  ./ddm_demo/tool/build_ios_simulator.sh
```

The Flutter source was downloaded as a GitHub archive, so its locally created
Git history reports `0.0.0-unknown`. The template `flutter_test` dependency was
removed because it applies a minimum Flutter version check; this does not
affect the runtime app or bytecode compiler versions, which remain pinned by
the engine and Dart SDK revisions.
