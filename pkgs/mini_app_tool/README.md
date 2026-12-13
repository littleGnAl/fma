# mini_app_tool

Build Dart Dynamic Modules (DDM) with the [pinned Flutter toolchain](../../docs/toolchain.md).
The CLI accepts one host project and one or more module projects. They can
belong to different Dart workspaces. Run `build --dry-run` to preview the
plan. The [development server](../mini_app_server/README.md) handles publication.

## Build the examples

Run the following commands from the repository root. The wrapper uses the
pinned Dart SDK and preserves the caller's working directory.

```bash
# Inspect the selected projects and output path.
./tool/mini_app.sh build --host examples/mini_app_host \
  --module examples/mini_apps/example_a_v1 \
  --module examples/mini_apps/example_a_v2 \
  --module examples/mini_apps/example_b \
  --dry-run

# Use the example host's development key for this build only.
MINI_APP_DEV_SIGNING_KEY=local-ddm-mvp-signing-key \
  ./tool/mini_app.sh build --host examples/mini_app_host \
    --module examples/mini_apps/example_a_v1 \
    --module examples/mini_apps/example_a_v2 \
    --module examples/mini_apps/example_b
```

The CLI has no default signing key. Supply `MINI_APP_DEV_SIGNING_KEY` when
building `.fma` packages. The shared key above is for local demos only.

| Option | Meaning |
| --- | --- |
| `--host <dir>` | Required host directory. |
| `--module <dir>` | Required at least once. Repeat for each module. The tool only processes the named projects. |
| `--mode` | Defaults to `debug`. Install the matching Release DDM engine before selecting `release`. |
| `--entrypoint <file>`, `--interface <file>` | Override the host pubspec for this build. Both paths are relative to the host package. |
| `--flutter-root <path>` | Takes precedence over `FLUTTER_ROOT`. The wrapper defaults to the repository's `flutter/`. Git checkouts must match the pinned revision. Source archives use the adjacent `.flutter-source-revision` marker. |
| `--output <path>` | Resolved relative to the host. Must be below its `build/` directory. Defaults to `build/mini_apps/<mode>`. |
| `--dry-run` | Validate the inputs and output location and print a JSON plan. The build skips dependency resolution, compilation and writes. |

Project directories may be absolute or relative to the working directory.
In preview mode, `dependencyCommands` lists the planned dependency commands.
The final compiler arguments depend on the generated package configurations.

## Configure the host

Declare the host entry point and dynamic interface in `pubspec.yaml`.
Each host chooses which APIs to expose to modules through its interface.

```yaml
flutter_mini_app:
  host:
    entrypoint: lib/main.dart
    interface: dynamic_interface_mini_app.yaml
```

The host entry point can be any existing Dart file in the package. The tool
uses it to compile `host.dill`. Build the actual host application with Flutter
using the same entry point, interface and toolchain.

The [protocol](../mini_app_protocol/README.md) defines `miniAppHostApiVersion`
(currently `2`). The tool writes it into the manifest and includes it in
`runtimeId`. Host and module package versions are separate.

## Configure a module

In the module's `pubspec.yaml`, use the standard semantic `version` and declare
`flutter_mini_app.module`. The entry function needs
`@pragma('dyn-module:entry-point')`.

```yaml
name: shop_app_v1
version: 1.0.0
flutter_mini_app:
  module:
    entrypoint: lib/module.dart
    mini_app:
      app_id: shop
      build_id: release.1
      assets:
        message.txt: assets/message.txt
```

- `entrypoint` names an existing Dart file within the package.
- Omit `mini_app` to emit raw DDM bytecode only. To produce a signed archive,
  specify both `app_id` and `build_id`. Each starts with an ASCII letter or
  digit and can contain letters, digits, periods, underscores and hyphens.
- `build_id` distinguishes builds within a version. It participates in the
  library prefix, SDK cache key and release identity checks.
- `assets` maps logical names to individual files relative to the module.
  Directory wildcards are unsupported. The tool writes each file under
  `assets/<logical-name>` and records its size and SHA-256. Read the example
  with `scope.assets.bytes('message.txt')`. Flutter's `Image.asset`,
  `rootBundle` and `AssetBundle` do not look up these files.

For entries, interfaces and assets inside a package, use relative paths with
no empty, `.` or `..` segments. Symlinks must resolve inside the package.
The CLI rejects unknown configuration fields. Put all custom settings under
`flutter_mini_app` in the pubspec. A separate `mini_app.yaml` has no effect.

## Build process

1. Parse the explicit projects and validate their configuration. Ordinary
   shared packages need no module declaration. Adding a module only requires
   another `--module` argument. The host can keep it out of `dependencies`.
2. Run `pub get` for the host and modules. Dart resolves each project's own
   dependencies and generates `package_config.json`. Workspace members can
   share the root configuration. Keep shared SDK and API versions compatible
   with the host and update its interface as new host APIs become available.
3. Compile the host kernel once. Compile the modules in package-name order
   with the pinned `dart2bytecode` compiler.
4. Assign the prefix `ddm/<packageName>/<version>` to raw modules and
   `miniapp/<appId>/<version>/<buildId>` to mini-apps. Each module name,
   prefix and app/version pair must be unique within the build. Multiple
   versions of the same app can coexist.
5. Package the declared mini-apps, verify their signatures and write a
   catalog of available versions per app.

The Dart entry point `runMiniAppTool` and the executable share this
implementation. Configuration, toolchain checks and build logic live in
`lib/src/`. The CLI has no dependency on the server package.

## Outputs and recovery

```text
<host>/build/mini_apps/<mode>/
  build.json                 Modules, artifacts and runtimeId
  host.dill
  modules/<package>.bytecode
  runtime_compatibility.txt  Inputs to the compatibility fingerprint
  runtime_id
  repository/                Only for modules declaring mini_app
    packages/<appId>-<version>-<sha256>.fma
    releases/<appId>.versions.json
```

Each `.fma` contains a schema 2 manifest, one `main` bytecode file and the
declared assets. Including the content hash in the filename prevents
collisions and keeps immutable cache URLs stable. The preview and
`build.json` use schema 2. Neither includes `devRepository` or publication
state. Schema 1 catalogs list `appId` and version metadata without an
`initialActiveVersion`.

The compatibility fingerprint covers Flutter and Dart revisions, the engine,
platform and host kernel files, dynamic interface, compiler snapshots, host
dependencies, mode and host API version. Rebuild the host and all modules
together after changing any of these inputs.

Compilation and packaging use a staging directory. Missing modules, invalid
configuration, dependency failures and compiler errors return a nonzero exit
code and preserve the previous successful output. An existing output must be
a directory below the host's `build/` with a regular `build.json` identifying
this tool (schema 1 or 2). Both preview and build reject symlinks as output
directories or ownership markers. Avoid concurrent builds to the same path.

## Migrate older configurations

| Previous setting or command | Action |
| --- | --- |
| `dynamic_module`, `dynamic_module_host` | Move to `flutter_mini_app.module` and `flutter_mini_app.host`. |
| `mini_app.initial`, `dev_repository` | Remove them. Select releases through the server. |
| `module.group`, `host.groups`, `--group`, `--workspace` | Remove them. Select projects explicitly with `--host` and `--module`. |
| `host_api_version` | Remove it. The shared protocol supplies the version. |
| `list`, `serve` | Use `build --dry-run` and the standalone server, respectively. |

The tool rejects legacy fields even if the replacement fields are present.
Standard pubspec fields and archive compatibility checks remain unchanged.

## Publish and test

Pass `repository/` to [mini_app_server](../mini_app_server/README.md) and
publish a version using its HTTP API. Existing packages can be promoted or
rolled back without recompiling. Repeat publication after each server restart.
See [manual setup](../../examples/mini_app_host/README.md#build-and-publish-manually).

Run `./tool/setup.sh` and `./tool/test.sh` from the repository root. CLI
tests cover independent projects and workspaces, real bytecode compilation,
signing, output ownership and recovery. The [simulator suite](../../examples/mini_app_host/README.md#automated-verification)
also exercises the iOS host.
