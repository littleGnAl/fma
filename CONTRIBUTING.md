# Contributing to Flutter MiniApp

Start with the [quick start](README.md#quick-start) and the
[toolchain guide](docs/toolchain.md). Work on a branch based on `main`.
For a bug report, include a minimal reproduction, expected and observed
behavior, the host OS, and the Flutter and Dart revisions. Remove signing
keys, tokens, local account paths and private package URLs from logs.

## Make a change

- Keep reusable behavior in `pkgs/`. The demo owns its UI, list of modules,
  release order and simulator orchestration under `examples/`.
- Use public package imports across packages. Keep implementation details in
  `lib/src/`. Document changes to exported Dart APIs with `///`, including
  failure modes, ownership and lifecycle when relevant.
- Add a regression test in the affected package's `test/` directory. Use
  `test/support/` for fixtures shared by multiple suites.
- When changing a wire format, check compatibility in the protocol, build
  tool, server and SDK. The manifest schema, release schema and host API
  version have separate purposes.
- Keep `pubspec.lock` changes intentional. Leave downloaded SDKs, build
  products and local signing material out of commits.

## Verify the change

Run these from the repository root. The first command prepares a dedicated
Flutter checkout. Run it again after a toolchain change.

```bash
./tool/setup.sh
./tool/test.sh
```

The test script checks shell syntax, formatting, static analysis and package
tests. To format changed Dart files, run
`./flutter/bin/cache/dart-sdk/bin/dart format <paths>`. For a focused
iteration using the default checkout, run one of these commands.

```bash
(cd pkgs/mini_app_protocol && ../../flutter/bin/cache/dart-sdk/bin/dart test)
(cd pkgs/mini_app_server && ../../flutter/bin/cache/dart-sdk/bin/dart test)
(cd pkgs/mini_app_tool && ../../flutter/bin/cache/dart-sdk/bin/dart test)
(cd pkgs/mini_app_sdk && ../../tool/use_ios_ddm.sh flutter test --no-pub)
```

For changes affecting the iOS host, loader, compiler or runtime, the simulator
suite also checks real DDM loading, release switches and offline startup.
It includes `./tool/test.sh`. On macOS with Xcode and an installed simulator,
run the following command.

```bash
./examples/mini_app_host/tool/test_ios_simulator.sh
```

In the pull request, describe the behavior change, any compatibility impact,
the checks you ran and any outstanding platform-specific checks. Link an
existing issue if one is relevant.
