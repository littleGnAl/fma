# Flutter DDM mini-app MVP

This workspace implements the vertical slice described in
[`../research/flutter-ddm-mini-app-framework-design.md`](../research/flutter-ddm-mini-app-framework-design.md):
a Flutter host resolves `miniapp://hello/home`, downloads a signed `.fmp` over
loopback HTTP, verifies and atomically caches it, loads its Dart bytecode with
DDM, obtains a `MiniAppFactory`, and opens `/home` and `/detail` through the SDK's
`MiniAppNavigator`. Shared UI is mounted through `MiniAppComponent`.

The checked-in MVP proves these behaviors on an iOS Simulator:

- hello v1 and v2 are separate `.fmp` ZIP packages with unique Dart library
  prefixes, a canonical manifest, payload hashes, a signature, and an asset;
- first open uses HTTP while a later process can open offline from cached
  release metadata and package bytes;
- release metadata is promoted after verification, loading, App creation, and
  the first visible frame; older healthy version metadata remains available;
- concurrent package preparation downloads once, and each package is loaded
  into a process once;
- a live App remains usable if its disk package is deleted;
- a running v1 session stays on v1 after v2 is published;
- a new session uses v2, and rollback makes later sessions reuse v1;
- the Simulator smoke mounts every dynamic Widget and executes the real
  `/home → /detail → back` Navigator round trip;
- routes and component exports are resolved by the App's factories, not by a
  manifest route table; unknown exports fail without quarantining valid code;
- shared components use provider-owned resources and navigation, with separate
  Widget state and a provider version pinned to their consumer scope;
- downloadable hello bytecode and `.fmp` files are not bundled in Runner.app.

## Layout

- `app`: host configuration, demo UI, and integration smoke orchestration.
- `packages/mini_app_protocol`: manifest models, ZIP builder, hashes, development
  signature, and package verifier.
- `packages/mini_app_sdk`: App, scope, lifecycle, navigation, and shared component
  contracts; internal host binding, preparation, DDM loader, release/cache
  adapters, version-locked sessions, and resource cleanup. See its
  [integration guide](packages/mini_app_sdk/README.md).
- `packages/mini_app_runtime`: compatibility re-export of the SDK host entry;
  it no longer owns a separate runtime implementation.
- `packages/feature_mini_app_hello_v1` and
  `packages/feature_mini_app_hello_v2`: real dynamic Flutter page modules.
- `packages/feature_mini_app_hello_shared`: page implementation compiled
  independently into each version's bytecode.
- `packages/host_api`: interface shared by the host and modules.
- `packages/feature_hello`: first bytecode module.
- `packages/feature_math`: second bytecode module.
- `packages/feature_widget`: bytecode-defined Flutter Widget module.
- `packages/dynamic_modules`: loader API vendored from the pinned Dart SDK.
- `dynamic_interface_mini_app.yaml`: narrow host contract used by the MVP; its
  Material facade exports only the classes the hello pages use.
- `dynamic_interface.yaml`: original logic/Widget experiment contract.
- `dynamic_interface_material_no_icons.yaml`: complete Material exports through
  a facade that hides `Icons`.
- `dynamic_interface_material_used_types.yaml`: a library-level interface
  through a facade that only shows the Material types used by the module.
- `dynamic_interface_narrow.yaml`: only the Material classes and members used
  by the current Widget module.
- `tool/build_bytecode.sh`: host kernel and module bytecode compiler.
- `tool/mini_app_mvp_config.sh`: single source for versions, build IDs, library
  prefixes, module files, and the development signing key.
- `tool/build_mini_app_repository.dart`: creates and verifies the `.fmp` files
  and release catalog.
- `tool/serve_mini_app_repository.dart`: loopback package server with development
  publish/rollback endpoints.
- `tool/build_ios_simulator.sh`: complete simulator build.
- `tool/test_mini_app_mvp.sh`: full automated online and offline acceptance run.
- `tool/compare_release_size.sh`: static-versus-DDM iOS Release size experiment.

## One-command validation

From the repository root:

```bash
./ddm_demo/tool/test_mini_app_mvp.sh
```

The script restores the pinned DDM Engine, runs analysis and all protocol/SDK/
adapter tests, compiles both uniquely prefixed modules, creates and verifies both `.fmp`
files, exercises the local release server, builds Runner.app, then launches an
available Simulator twice. The first launch must log the online
v1 → v2 → v1 result after four mounted route round trips; after the server is
stopped, the second launch must mount v1 from the offline cache and complete
another route round trip.

The Widget tests exercise `MiniAppManager`, `MiniAppNavigator`, and
`MiniAppComponent` with controlled external transport/storage/DDM adapters.
The Simulator smoke separately verifies the actual DDM loader and dynamic UI.

Set `SIMULATOR_ID=<udid>` to choose a Simulator. Otherwise an already booted
device is preferred, followed by the first available device.

## Manual run

Build the repository and start the loopback server in the first terminal:

```bash
./use_ios_ddm.sh apply
cd ddm_demo
PUB_HOSTED_URL=https://pub.flutter-io.cn \
  ../flutter/bin/cache/dart-sdk/bin/dart pub get
./tool/build_bytecode.sh
../flutter/bin/cache/dart-sdk/bin/dart run \
  tool/serve_mini_app_repository.dart \
  --repository build/mini_app_repository \
  --port 8088
```

Build, install, and launch the host from another terminal:

```bash
MINI_APP_BASE_URL=http://127.0.0.1:8088/ \
SIMULATOR_ID=<simulator-udid> \
  ./ddm_demo/tool/build_ios_simulator.sh
```

The host UI opens `/home` with `appId: 'hello'` and exposes development-only
publish/rollback controls. The automated smoke publishes v2 during a live v1
run and verifies that `/detail` remains on v1. Ordinary runs stay cached for
five idle minutes; the smoke uses zero idle retention to exercise new sessions.
Closing a page does not itself force a version change.

The output app is:

```text
ddm_demo/app/build/ios/iphonesimulator/Runner.app
```

The generated repository is under `ddm_demo/build/mini_app_repository`. The
build script verifies that Runner.app uses the active DDM Flutter.framework.
The acceptance script additionally verifies that the downloaded mini-app code
is absent from the app bundle.

`build_bytecode.sh` computes `build/mini_app_runtime_id` as a SHA-256
compatibility fingerprint. Its descriptor includes the Flutter and Dart
revisions, DDM Engine binary, platform dill, host dill, dynamic interface,
compiler snapshots, package configuration, build mode, and host API version.
The same generated value is written into release/package metadata and compiled
into the host; a caller-supplied mismatching runtime ID is rejected.

The App-factory migration uses manifest schema **2** and host API **2**, without
`routes` or `entryRoute`. It is intentionally incompatible with registrar-based
schema-1 packages. Rebuild both the host and `.fmp` packages together.

## Security boundary

This is a first-party MVP on one root isolate, not a third-party sandbox. The
`DevHmacManifestSigner` implements the separate build-side `ManifestSigner` and
host-side `ManifestVerifier` contracts with one symmetric development key. It
only demonstrates the signed-manifest protocol. Production must provide an
asymmetric verifier in the host and keep the private signer outside the app.
The local publish/rollback endpoint binds only to loopback and is development
tooling.

## Earlier DDM experiments

The original logic, stateful Widget, dynamic-interface, and Release size
experiments remain in the workspace. The MVP build excludes their broader host
API by default; set `BUILD_LEGACY_DDM_EXPERIMENTS=true` together with the
appropriate legacy `DYNAMIC_INTERFACE` when rebuilding those bytecode assets.

### Dynamic Flutter Widget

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

### Compiler target and Flutter Tool forwarding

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

### iOS Release size comparison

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

The mini-app contract is the default for the MVP build. The whole-library
interface remains available for the earlier experiment because it permits
future modules to use any public Material API. The narrow interface must be
updated whenever a module starts using another host API.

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
Git history reports `0.0.0-unknown`. The workspace pins
`leak_tracker_flutter_testing: 3.0.10` as a dependency override (the same version
requested by this checkout's `flutter_test`) to bypass its Flutter-version
metadata check. No Flutter/DDM source or package source is modified. Run Flutter
commands through `use_ios_ddm.sh` so the pinned engine cache is preserved.
