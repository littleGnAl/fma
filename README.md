# Flutter MiniApp (FMA)

> [!WARNING]
> FMA is a personal toy project and a **work in progress (WIP)**.
> It has been tested end to end only on iOS.
>
> **Do not use FMA in your projects.**

Flutter MiniApp lets a Flutter host open independently versioned pages and
embed components from another first-party app. It uses Dart Dynamic Modules
(DDM) to load signed `.fma` packages containing bytecode and assets.

The example host runs on the iOS Simulator with a pinned Flutter engine and
Dart's [experimental DDM loader](pkgs/dynamic_modules/README.md). Load only
trusted modules. They run in the host's Dart isolate and share its privileges.
The demo HMAC key and loopback server are for local development only.

## Quick start

Use macOS with Xcode and an installed iOS Simulator to run the demo. Linux
x64 can run the package tests and compile the example modules. Both paths
need Bash, Git, curl, unzip and shasum.

```bash
git clone https://github.com/littleGnAl/fma.git
cd fma
./tool/setup.sh
./tool/test.sh
```

Setup fetches the [pinned Flutter revision](.flutter-source-revision) into
`flutter/`, verifies the Debug DDM archive and resolves the workspace.
On macOS it backs up and replaces that checkout's Debug iOS engine.
Use a dedicated checkout. If you already export `FLUTTER_ROOT`, see the
[toolchain guide](docs/toolchain.md) before running setup.

### Run the demo on macOS

```bash
./examples/mini_app_host/tool/run_demo.sh
```

Example A opens automatically. Edit a detail page, pick a color in Example B,
or increment B's counter inside A. Keep the terminal open during downloads.
After both apps have opened, press Ctrl-C to stop the server and relaunch the
host to try the offline cache. The [demo guide](examples/mini_app_host/README.md)
covers device selection, publishing and rollback.

### Preview a build on Linux or macOS

```bash
./tool/mini_app.sh build --host examples/mini_app_host \
  --module examples/mini_apps/example_a_v1 \
  --module examples/mini_apps/example_a_v2 \
  --module examples/mini_apps/example_b \
  --dry-run
```

The JSON plan lists the selected modules, output directory and dependency
commands. To compile, set `MINI_APP_DEV_SIGNING_KEY` and remove `--dry-run`.
By default the tool writes to `<host>/build/mini_apps/debug/`. The development
server starts with no published versions. [Build and publish the examples](examples/mini_app_host/README.md#build-and-publish-manually)
to make them available to new sessions.

## How it works

1. The [build tool](pkgs/mini_app_tool/README.md) reads `flutter_mini_app`
   from each selected project's `pubspec.yaml`. It compiles the host kernel
   and modules, then packages the declared mini-apps and writes version catalogs.
2. The [server](pkgs/mini_app_server/README.md) exposes the selected release
   for each app and serves the package files. Publishing changes the selection
   for future sessions.
3. The [SDK](pkgs/mini_app_sdk/README.md) verifies the signed manifest, package
   identity and runtime compatibility before loading code. A session keeps its
   version until it closes. A successful first display makes that release
   eligible for offline fallback while its files remain cached.

With `MiniAppHost` installed above the host Navigator, a page can await a
result from another app. The example uses [Example B's page factory](examples/mini_apps/example_shared/lib/example_b.dart).

```dart
final color = await MiniAppNavigator.of(context).push<String>(
  '/home',
  appId: 'example_b',
);
```

## Repository layout

| Path | Purpose |
| --- | --- |
| [pkgs/mini_app_sdk](pkgs/mini_app_sdk/README.md) | Host integration, navigation, shared components and session lifecycle |
| [pkgs/mini_app_protocol](pkgs/mini_app_protocol/README.md) | Archive format, signatures, release metadata and host API version |
| [pkgs/mini_app_tool](pkgs/mini_app_tool/README.md) | Build CLI and DDM compiler checks |
| [pkgs/mini_app_server](pkgs/mini_app_server/README.md) | Local release and download service |
| [pkgs/dynamic_modules](pkgs/dynamic_modules/README.md) | Vendored loader matching the pinned Dart SDK |
| [examples](examples/README.md) | iOS host, demo modules and shared UI exports |
| [tool](tool/) | Setup, verification and pinned Flutter commands |
| [docs](docs/README.md) | Architecture, toolchain setup and glossary |

See [Contributing](CONTRIBUTING.md) for focused tests, the full simulator
check and guidelines for changes to public contracts.

## License

[MIT](LICENSE) © 2026 Littlegnal. The vendored Dart loader retains its
[upstream BSD license](pkgs/dynamic_modules/LICENSE).
