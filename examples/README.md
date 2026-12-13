# Examples

The [example host](mini_app_host/README.md) opens Example A automatically.
Try editing a detail page, picking a color in Example B and using B's counter
and detail page from A. The SDK downloads and loads real packages.

On macOS, follow the [quick start](../README.md#quick-start) and install an
iOS Simulator. Run the demo from the repository root.

```bash
./examples/mini_app_host/tool/run_demo.sh
```

The script builds the modules, starts the development server, publishes the
initial versions and launches the host. Press Ctrl-C to stop the service
and try the [offline restart](mini_app_host/README.md#test-an-offline-restart).

| Project | Role |
| --- | --- |
| [mini_app_host](mini_app_host/README.md) | Installs the SDK, opens Example A and runs the DDM integration checks. |
| `mini_apps/example_a_v1`, `mini_apps/example_a_v2` | Two versions of Example A compiled into separate archives. |
| `mini_apps/example_b` | Provides a color picker, counter component and component detail page. |
| `mini_apps/example_shared` | Shared business code used as a regular Dart dependency. |
| [mini_app_material](mini_app_material/README.md) | Material types the host makes available to the modules. |

The SDK in `pkgs/mini_app_sdk/` manages downloads, caching, navigation,
lifecycle and component references. The examples own the UI, configuration,
publication order and test scenarios. Add new demo modules to the example
scripts. The build CLI accepts explicit `--host` and `--module` arguments
even for projects outside this Dart workspace.

Run `./tool/test.sh` for static analysis and package tests. The full
`./examples/mini_app_host/tool/test_mini_app_mvp.sh` suite includes those
checks. [Earlier size measurements](../docs/research/ddm-release-size-comparison.md)
describe a separate experiment.
