# MiniApp example host

This iOS host opens Example A (`example_a`) from a downloaded `.fma` package.
Its home page includes a counter provided by Example B (`example_b`) and links
to the detail editor and color picker. Neither app is a static host dependency.
The installed host contains no mini-app bytecode or `.fma` archives.

## Start the demo

Follow the [quick start](../../README.md#quick-start) on macOS with Xcode and
an installed iOS Simulator. From the repository root, run the demo script.

```bash
./examples/mini_app_host/tool/run_demo.sh
```

The script builds Example A v1 and v2 and Example B, starts a local server,
publishes A v1 and B, then builds, installs and launches the host. It prefers
a booted simulator and otherwise starts an available one. Keep the terminal
open for downloads. Note the printed simulator ID.

To select a device and port explicitly, replace `YOUR_UDID` with a device ID
from `xcrun simctl list devices available`.

```bash
SIMULATOR_ID=YOUR_UDID MINI_APP_DEMO_PORT=8088 \
  ./examples/mini_app_host/tool/run_demo.sh
```

An occupied port causes an error and leaves the existing service alone.
Ctrl-C stops the server this script started and leaves the app installed.
Running the script again publishes the initial versions.

## What to try

| Action | Expected behavior |
| --- | --- |
| Launch the app | `MiniAppNavigator` opens Example A. The SDK shows a splash while resolving, downloading, verifying, caching and loading the module and preparing the page. |
| Edit a detail | A passes the current value to a new page. Confirming the edit returns a string with `pop` and updates the home page. |
| Pick a color | A opens B with `appId: 'example_b'`. Selecting a color returns it to A. Cancelling preserves the previous value. |
| Increment the counter | `MiniAppComponent` embeds B's counter. Each mounted instance maintains its own count. |
| Open the counter's detail page | The component navigates in its provider's context. The count survives the return. |
| Read an asset | The detail page reads `message.txt` from `MiniAppScope.assets` in the active package. |

The UI uses the names Example A and Example B. Versions, session IDs and
publication controls stay outside the demo UI. The [Material exports](../mini_app_material/README.md)
and `dynamic_interface_mini_app.yaml` define which Flutter APIs the modules
can use. The SDK manages downloads, navigation, lifecycle and references.

## Publish and roll back

With the demo running, use a second terminal to publish Example A v2.
Adjust the port if you set `MINI_APP_DEMO_PORT`. The versions below come
from the example pubspecs.

```bash
curl -fsS -X POST 'http://127.0.0.1:8088/_admin/example_a/active?version=2.0.0'
```

Live sessions keep their versions. Shared components also keep the provider
version pinned to their consumer's scope. Set `SIMULATOR_ID` to the ID
printed by the script and start a new session to pick up the change.

```bash
export SIMULATOR_ID=YOUR_UDID
xcrun simctl terminate "$SIMULATOR_ID" dev.flutter.ddm.ddmApp
xcrun simctl launch "$SIMULATOR_ID" dev.flutter.ddm.ddmApp
```

To roll back, publish v1 and repeat the two `simctl` commands.

```bash
curl -fsS -X POST 'http://127.0.0.1:8088/_admin/example_a/active?version=1.0.0'
```

## Test an offline restart

1. While online, wait for A's home page and B's counter. Open the detail
   editor and color picker to exercise both apps.
2. Press Ctrl-C in the demo terminal to stop the server.
3. Terminate and launch the host using the commands above.
4. Try the pages and component again. The SDK uses the last healthy release
   records and locally cached packages.

An app must have opened successfully before it can be available offline.
The OS can clear the temporary cache. The UI reflects the SDK's actual
loading state throughout this test.

## Build and publish manually

From the repository root, build the three modules and start the
[server](../../pkgs/mini_app_server/README.md). These steps also run on Linux.

```bash
export MINI_APP_DEV_SIGNING_KEY=local-ddm-mvp-signing-key
./tool/mini_app.sh build --host examples/mini_app_host \
  --module examples/mini_apps/example_a_v1 \
  --module examples/mini_apps/example_a_v2 \
  --module examples/mini_apps/example_b
./flutter/bin/cache/dart-sdk/bin/dart run pkgs/mini_app_server/bin/mini_app_server.dart \
  --repository examples/mini_app_host/build/mini_apps/debug/repository
```

Publish both apps from another terminal.

```bash
curl -fsS -X POST 'http://127.0.0.1:8088/_admin/example_a/active?version=1.0.0'
curl -fsS -X POST 'http://127.0.0.1:8088/_admin/example_b/active?version=1.0.0'
```

On macOS, build and launch the host using the same development key as the
packager. Replace `YOUR_UDID` with the simulator ID.

```bash
MINI_APP_DEV_SIGNING_KEY=local-ddm-mvp-signing-key \
MINI_APP_BASE_URL=http://127.0.0.1:8088/ \
SKIP_DDM_BYTECODE_BUILD=true SIMULATOR_ID=YOUR_UDID \
  ./examples/mini_app_host/tool/build_ios_simulator.sh
```

The server needs no signing key. It starts with every app unpublished and
keeps release selections in memory. Rebuilding replaces the output directory.
Restart the service and republish after rebuilding.

## Automated verification

The full test includes static analysis, package tests, DDM compilation and
online and offline simulator checks.

```bash
./examples/mini_app_host/tool/test_mini_app_mvp.sh
```

Optionally set `SIMULATOR_ID` to select a device. The script publishes A v1,
then v2, then v1 again. It restarts the host at each stage and once more
after stopping the server. Each run checks the detail result, cross-app
color selection, counter, provider navigation, code markers and packaged
assets. SDK tests separately verify session version pinning.

The script sets `MINI_APP_AUTORUN_SMOKE` and writes the expected values for
each stage to `tmp/mini_app_smoke.json` in the simulator app's data directory.
The automated driver uses the public SDK and real pages. The script controls
publication externally. Manual launches leave the driver disabled.

The test also checks that the host contains no mini-app archives or bytecode,
that the compatibility descriptor matches `runtimeId` and that the embedded
engine matches the DDM toolchain. Keep the demo HMAC key and local publication
endpoints limited to development.
