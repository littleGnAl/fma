# dynamic_modules

This package contains the experimental Dart Dynamic Modules loader used by
[`mini_app_sdk`](../mini_app_sdk/README.md). The SDK loads a verified module
and calls its zero-argument entry point, annotated with
`@pragma('dyn-module:entry-point')`.

[`lib/dynamic_modules.dart`](lib/dynamic_modules.dart) is vendored from
[dart-lang/sdk at `c3c8164`](https://github.com/dart-lang/sdk/blob/c3c8164fe3982662b1118c56911e739644bcdcfe/pkg/dynamic_modules/lib/dynamic_modules.dart).
It uses `dart:_internal`, so the analyzer exception is scoped to this package.
Update the loader together with the pinned Dart SDK and DDM engine.

The upstream [BSD license](LICENSE) and [Dart project authors](https://github.com/dart-lang/sdk/blob/c3c8164fe3982662b1118c56911e739644bcdcfe/AUTHORS)
apply to the vendored code.
