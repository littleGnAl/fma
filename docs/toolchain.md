# Pinned Flutter and DDM toolchain

The compiler, patched platform, Dart SDK and iOS engine must agree on the
runtime interface. A stock Flutter stable checkout cannot run this demo.

| Input | Pinned revision |
| --- | --- |
| [Flutter and engine](https://github.com/flutter/flutter/commit/ca65e673b81f382debd360b837c0359597995119) | `ca65e673b81f382debd360b837c0359597995119` |
| [Dart SDK](https://github.com/dart-lang/sdk/commit/c3c8164fe3982662b1118c56911e739644bcdcfe) | `c3c8164fe3982662b1118c56911e739644bcdcfe` |

The [build tool](../pkgs/mini_app_tool/README.md) uses the `flutter` target
and Flutter's patched `platform_strong.dill` for both the host and modules.
It generates `host.dill` with `--no-aot` and the host's dynamic interface.
Then `dart2bytecode` imports that kernel with `--import-dill` and checks the
module against the same interface with `--validate`. The
[iOS build script](../examples/mini_app_host/tool/build_ios_simulator.sh)
passes the interface to Flutter with `--extra-front-end-options=--dynamic-interface=<path>`.

## Set up a dedicated checkout

Run `./tool/setup.sh` from the repository root. By default the script fetches
a shallow Flutter Git checkout into `flutter/`, downloads the [Debug archive](https://storage.googleapis.com/flutter_infra_release/flutter/ca65e673b81f382debd360b837c0359597995119/ios-ddm/artifacts.zip)
as `ios-ddm-artifacts.zip` and checks its SHA-256 before extraction.
[The shell toolchain settings](../tool/src/toolchain.sh) contain the expected
digests. Existing Git checkouts must already be at the pinned commit.

- **macOS** needs Xcode and an iOS Simulator runtime. Setup prepares the Flutter
  cache and installs the Debug DDM engine in the selected checkout. It saves
  the standard engine in the sibling `ios.standard` directory.
- **Linux x64** uses Flutter's desktop test runner. Setup extracts the
  simulator binary for the compiler's compatibility hash. Running the iOS host
  and exercising the real DDM loader require macOS.

The scripts accept these environment variables. Use absolute paths so commands
run from subdirectories resolve to the same files.

| Variable | Default and purpose |
| --- | --- |
| `FLUTTER_ROOT` | `<repository>/flutter`. A custom path must point to a dedicated Git checkout at the pinned revision. Unset it to leave a system Flutter installation alone. |
| `DDM_ARCHIVE` | `<repository>/ios-ddm-artifacts.zip`. Supply an existing file to use a local download. |
| `DDM_RELEASE_ARCHIVE` | `<repository>/ios-release-ddm-artifacts.zip`. Only required for Release builds. |
| `FLUTTER_STORAGE_BASE_URL` | `https://storage.googleapis.com` for Flutter artifacts. A mirror must serve the same revision and archive. |
| `PUB_HOSTED_URL` | `https://pub.flutter-io.cn` to match `pubspec.lock`. Changing the registry can rewrite lockfile URLs. |

## Run and restore Flutter on macOS

Use the wrapper for Flutter commands to preserve the pinned engine revision.
The demo and simulator checks call it automatically.

```bash
./tool/use_ios_ddm.sh status
./tool/use_ios_ddm.sh flutter devices
./tool/use_ios_ddm.sh restore
```

After restoring the standard engine, run `./tool/use_ios_ddm.sh apply` to
install the verified Debug artifact again. For `build --mode release`,
download the separate [Release archive](https://storage.googleapis.com/flutter_infra_release/flutter/ca65e673b81f382debd360b837c0359597995119/ios-release-ddm/artifacts.zip)
and use `apply-release`. Undo it with `restore-release`.

If setup reports a checksum mismatch, check the download and revision before
retrying. If the wrapper reports an unexpected cache with an existing backup,
use a fresh dedicated checkout and preserve the backup. When Flutter, the
dynamic interface or the host changes, rebuild the host and all modules
together. Each build records the inputs to `runtime_id` in
`runtime_compatibility.txt`.
