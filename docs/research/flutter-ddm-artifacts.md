# Flutter Dart Dynamic Modules (DDM) artifacts

Flutter added a dedicated DDM builder in [2376fa02f1bee79dea0ee061695e205eed91f89c](https://github.com/flutter/flutter/commit/2376fa02f1bee79dea0ee061695e205eed91f89c) ([flutter/flutter#162855](https://github.com/flutter/flutter/pull/162855)). Its [linux_android_aot_engine_ddm.json](https://github.com/flutter/flutter/blob/2376fa02f1bee79dea0ee061695e205eed91f89c/engine/src/flutter/ci/builders/linux_android_aot_engine_ddm.json) configuration passes
`--gn-args=dart_dynamic_modules=true`.

## Finding an engine revision

Flutter 3.19.6 uses engine `c4cd48e186460b32d44585ce3c103271ab676355`.
That build dates from 2024, before the builder landed in February 2025.
See [Flutter 3.19.6 engine.version](https://github.com/flutter/flutter/blob/3.19.6/bin/internal/engine.version) and the [Flutter 3.19.6 GCS directory](https://console.cloud.google.com/storage/browser/flutter_infra_release/flutter/c4cd48e186460b32d44585ce3c103271ab676355).

Revision `382be0028d370607f76215a9be322e5514b263e0` includes the following
artifacts in Google Cloud Storage (GCS). See the [GCS directory](https://console.cloud.google.com/storage/browser/flutter_infra_release/flutter/382be0028d370607f76215a9be322e5514b263e0) and [Huawei mirror](https://mirrors.huaweicloud.com/flutter/flutter_infra/flutter/382be0028d370607f76215a9be322e5514b263e0/).

| Architecture | Mode | Archive | Size |
| --- | --- | --- | ---: |
| Android ARM64 | Release | [android-arm64-release-ddm/artifacts.zip](https://storage.googleapis.com/flutter_infra_release/flutter/382be0028d370607f76215a9be322e5514b263e0/android-arm64-release-ddm/artifacts.zip) | 36.7 MiB |
| Android ARM64 | Debug | [android-arm64-ddm/artifacts.zip](https://storage.googleapis.com/flutter_infra_release/flutter/382be0028d370607f76215a9be322e5514b263e0/android-arm64-ddm/artifacts.zip) | 150.4 MiB |
| Android x64 | Release | [android-x64-release-ddm/artifacts.zip](https://storage.googleapis.com/flutter_infra_release/flutter/382be0028d370607f76215a9be322e5514b263e0/android-x64-release-ddm/artifacts.zip) | 36.8 MiB |
| Android x64 | Debug | [android-x64-ddm/artifacts.zip](https://storage.googleapis.com/flutter_infra_release/flutter/382be0028d370607f76215a9be322e5514b263e0/android-x64-ddm/artifacts.zip) | 98.7 MiB |

The Android ARM64 release directory also contains [linux-x64.zip](https://storage.googleapis.com/flutter_infra_release/flutter/382be0028d370607f76215a9be322e5514b263e0/android-arm64-release-ddm/linux-x64.zip) (2.3 MiB), [analyze-snapshot-linux-x64.zip](https://storage.googleapis.com/flutter_infra_release/flutter/382be0028d370607f76215a9be322e5514b263e0/android-arm64-release-ddm/analyze-snapshot-linux-x64.zip)
(1.1 MiB) and [symbols.zip](https://storage.googleapis.com/flutter_infra_release/flutter/382be0028d370607f76215a9be322e5514b263e0/android-arm64-release-ddm/symbols.zip) (37.6 MiB). The SDK archive is [dart-sdk-linux-x64-ddm.zip](https://storage.googleapis.com/flutter_infra_release/flutter/382be0028d370607f76215a9be322e5514b263e0/dart-sdk-linux-x64-ddm.zip) (131.8 MiB).
The `ddm` suffix identifies Dart Dynamic Modules builds.

```text
android-arm64-ddm/
android-arm64-release-ddm/
android-x64-ddm/
android-x64-release-ddm/
dart-sdk-linux-x64-ddm.zip
```

## Master and stable builds

On 2026-08-20 the latest stable version was Flutter 3.47.0 (Dart 3.13.0).

- Flutter release commit `4cf24164269a5ebf0c16a028a00727d0e77bbb05`
- Engine artifact revision `5f77625673248ee5846fbcaf5d3e1a3878386fd7`
- Engine content hash `59d54a2b2896a6bbf356c94b7fac7b9e235bdacd`

The [Flutter 3.47.0 engine.version](https://github.com/flutter/flutter/blob/3.47.0/bin/internal/engine.version) points to a revision with ordinary engine artifacts. The following
DDM artifacts are absent from the [Flutter 3.47.0 engine GCS directory](https://console.cloud.google.com/storage/browser/flutter_infra_release/flutter/5f77625673248ee5846fbcaf5d3e1a3878386fd7).

```text
android-arm64-ddm/
android-arm64-release-ddm/
android-x64-ddm/
android-x64-release-ddm/
dart-sdk-linux-x64-ddm.zip
```

The Android AOT, Android debug, host and iOS DDM builders ran only on
`master`. See [Flutter 3.47.0 CI](https://raw.githubusercontent.com/flutter/flutter/refs/tags/3.47.0/engine/src/flutter/.ci.yaml) and [CI at ca65e673](https://github.com/flutter/flutter/blob/ca65e673b81f382debd360b837c0359597995119/engine/src/flutter/.ci.yaml#L308).

```yaml
- name: Linux linux_android_aot_engine_ddm
  enabled_branches:
    # Don't run this on release branches
    - master
  properties:
    release_build: "true"
```

`enabled_branches` excludes stable and release candidates. The
`release_build` property selects the `flutter_infra_release` upload bucket.
For an example of published artifacts, see [master commit ca65e673b81f382debd360b837c0359597995119](https://github.com/flutter/flutter/commit/ca65e673b81f382debd360b837c0359597995119) and the [GCS directory for ca65e673](https://console.cloud.google.com/storage/browser/flutter_infra_release/flutter/ca65e673b81f382debd360b837c0359597995119).

The stable source includes the DDM implementation and builder configuration,
but the published stable engine and Dart SDK were built without
`dart_dynamic_modules=true`. Keep the engine and SDK on the same revision.
For an exact 3.47.0 match, build from that tag.

```bash
cd engine/src
et build --config ci/android_release_arm64_ddm
```

## Local iOS experiment

At `ca65e673b81f382debd360b837c0359597995119` the Flutter tool had no
`--enable-ddm` switch or artifact selector. The experimental iOS archives
fit Flutter's cache layout. The Android archives lacked the complete Maven
layout required by the Gradle plugin, so the same approach would fail with
`flutter run` on Android.

The [iOS DDM builder](https://github.com/flutter/flutter/blob/ca65e673b81f382debd360b837c0359597995119/engine/src/flutter/ci/builders/mac_ios_engine_ddm.json) combined three debug configurations into [ios-ddm/artifacts.zip](https://storage.googleapis.com/flutter_infra_release/flutter/ca65e673b81f382debd360b837c0359597995119/ios-ddm/artifacts.zip).

- ARM64 device — `ci/ios_debug_ddm`
- x64 simulator on Intel — `ci/ios_debug_sim_ddm`
- ARM64 simulator on Apple Silicon — `ci/ios_debug_sim_arm64_ddm`

The builder also produced [ios-release-ddm/artifacts.zip](https://storage.googleapis.com/flutter_infra_release/flutter/ca65e673b81f382debd360b837c0359597995119/ios-release-ddm/artifacts.zip). It did not produce `ios-profile-ddm`.

### Running the debug engine on a simulator

Use a dedicated SDK checkout at the matching commit. Mixing these artifacts
with Flutter 3.47.0 is unsupported.

```bash
FLUTTER_ROOT=/path/to/flutter
DDM_DIR=/tmp/flutter-ios-ddm

git -C "$FLUTTER_ROOT" checkout ca65e673b81f382debd360b837c0359597995119
"$FLUTTER_ROOT/bin/flutter" precache --ios

mkdir -p "$DDM_DIR"
curl -L \
  https://storage.googleapis.com/flutter_infra_release/flutter/ca65e673b81f382debd360b837c0359597995119/ios-ddm/artifacts.zip \
  -o "$DDM_DIR/artifacts.zip"
```

Back up the regular debug engine before unpacking the DDM archive. Check
that `ios.normal` is available as a backup name first.

```bash
mv \
  "$FLUTTER_ROOT/bin/cache/artifacts/engine/ios" \
  "$FLUTTER_ROOT/bin/cache/artifacts/engine/ios.normal"

mkdir -p "$FLUTTER_ROOT/bin/cache/artifacts/engine/ios"
ditto -x -k \
  "$DDM_DIR/artifacts.zip" \
  "$FLUTTER_ROOT/bin/cache/artifacts/engine/ios"
```

Inspect the device and simulator slices of `Flutter.xcframework`.

```bash
plutil -p \
  "$FLUTTER_ROOT/bin/cache/artifacts/engine/ios/Flutter.xcframework/Info.plist"
```

List the devices, then replace `YOUR_UDID` with a simulator ID.

```bash
"$FLUTTER_ROOT/bin/flutter" devices
"$FLUTTER_ROOT/bin/flutter" run --debug -d YOUR_UDID
```

This verifies that the engine includes the dynamic module interpreter.
Compiling, distributing and loading a module each require additional steps.
A forced `flutter precache` or SDK revision change can restore the regular
engine.

## Bytecode target and dynamic interface

These findings apply to `ca65e673b81f382debd360b837c0359597995119` and its
pinned Dart SDK.

### Choosing a target

`dart2bytecode` emits Dart VM bytecode. Its `--target` option selects the
common front end (CFE) target model. See the [dart2bytecode source](https://dart.googlesource.com/sdk/+/refs/heads/base/pkg/dart2bytecode/lib/dart2bytecode.dart) and [Flutter target model](https://github.com/flutter/flutter/blob/ca65e673b81f382debd360b837c0359597995119/packages/flutter_tools/lib/src/build_system/targets/common.dart#L229).

```text
vm (default)
flutter
flutter_runner
dart_runner
```

Use `vm` for a plain Dart VM host and the Dart SDK DDM examples. Use
`flutter` for Flutter hosts, the patched platform dill and modules importing
`dart:ui` or Flutter packages. The host baseline and module must agree on
the target, platform dill, package configuration, Dart defines, dynamic
interface and SDK revision. This project uses these options.

```bash
--target flutter
--platform "$FLUTTER_ROOT/bin/cache/artifacts/engine/common/flutter_patched_sdk/platform_strong.dill"
```

### Forwarding compiler options

Both `flutter run` and `flutter build ios` accept a hidden option that passes
arguments through to the frontend server.

```text
--extra-front-end-options
```

An AOT build can supply the dynamic interface directly.

```bash
flutter build ios \
  --release \
  --extra-front-end-options=--dynamic-interface=/absolute/path/dynamic_interface.yaml
```

The bundled `frontend_server_aot.dart.snapshot --help` lists both flags.

```text
--dynamic-interface
--dump-detailed-dynamic-interface
```

See [flutter run flag registration](https://github.com/flutter/flutter/blob/ca65e673b81f382debd360b837c0359597995119/packages/flutter_tools/lib/src/commands/run.dart#L460), [flutter build ios flag registration](https://github.com/flutter/flutter/blob/ca65e673b81f382debd360b837c0359597995119/packages/flutter_tools/lib/src/commands/build_ios.dart#L907), [Flag definitions](https://github.com/flutter/flutter/blob/ca65e673b81f382debd360b837c0359597995119/packages/flutter_tools/lib/src/runner/flutter_command.dart#L999) and [Frontend server arguments](https://github.com/flutter/flutter/blob/ca65e673b81f382debd360b837c0359597995119/packages/flutter_tools/lib/src/compile.dart#L397).

### AOT and debug/JIT behavior

The non-incremental compiler passes `dynamicInterfaceUri` to
`compileToKernel`. The incremental branch uses `IncrementalCompiler` without
passing the URI. Flutter debug builds use `--incremental --initialize-from-dill`.
Profile and release builds compile the AOT kernel non-incrementally.

| Command | Forwards flag | Applies interface to host |
| --- | --- | --- |
| `flutter build ios --release` or `--profile` | Yes | Yes |
| `flutter run --release` or `--profile` | Yes | Yes |
| `flutter run` in debug mode | Yes | No |
| `flutter build ios --debug` | Yes | No |

See [Flutter debug incremental compilation](https://github.com/flutter/flutter/blob/ca65e673b81f382debd360b837c0359597995119/packages/flutter_tools/lib/src/compile.dart#L381), [Flutter AOT initialization](https://github.com/flutter/flutter/blob/ca65e673b81f382debd360b837c0359597995119/packages/flutter_tools/lib/src/build_system/targets/common.dart#L292) and [Frontend server dynamic interface and incremental compilation](https://dart.googlesource.com/sdk/+/refs/tags/3.12.0-164.0.dev/pkg/frontend_server/lib/frontend_server.dart#613). This table describes compiler behavior. The
availability of engine artifacts is a separate constraint.

For AOT, `--extra-front-end-options` works with the stock Flutter tool.
Generate a separate non-AOT, non-incremental `host_no_aot.dill` with the
same interface for `dart2bytecode --import-dill`.

The iOS Simulator requires debug/JIT. At the time of this experiment,
the open questions were how to supply a custom non-incremental kernel or
add incremental dynamic interface support to the frontend server. Dart's
DDM documentation described AOT as the primary path and JIT support as
incomplete.
