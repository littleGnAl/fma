# iOS Release DDM size comparison

Measured on the pinned Flutter/Engine revision
`ca65e673b81f382debd360b837c0359597995119` and Dart revision
`c3c8164fe3982662b1118c56911e739644bcdcfe` using arm64 iOS Release builds with
code signing disabled.

The [official Dart Dynamic Modules documentation](https://github.com/dart-lang/sdk/blob/main/pkg/dynamic_modules/README.md)
explains that enabling DDM adds an interpreter to the runtime and makes AOT
retain APIs exposed by the dynamic interface, reducing tree-shaking and other
closed-world optimizations. All three bytecode files are counted inside the DDM
package sizes below.

| Metric | Static baseline | DDM dynamic | Difference |
|---|---:|---:|---:|
| Runner.app logical files | 13.99 MiB | 35.85 MiB | +21.85 MiB (+156.2%) |
| Unsigned compressed IPA | 6.00 MiB | 13.30 MiB | +7.30 MiB (+121.6%) |
| Flutter Engine binary | 9.01 MiB | 9.17 MiB | +0.16 MiB (+1.8%) |
| App AOT snapshot | 3.73 MiB | 24.22 MiB | +20.49 MiB (+548.7%) |
| Flutter assets | 110.49 KiB | 1.32 MiB | +1.21 MiB (+1120.8%) |
| Dynamic bytecode (included above) | 0 B | 8.15 KiB | +8.15 KiB |

The static baseline uses the standard Release Engine and links equivalent
feature behavior directly into AOT. It contains no `.bytecode` files.

For a more focused tree-shaking check, the DDM control and functional DDM build
use the same DDM Engine, host source, loader, and bytecode. The only build
difference is `--dynamic-interface`:

| DDM-only metric | Without interface | With interface | Difference |
|---|---:|---:|---:|
| App AOT snapshot | 3.73 MiB | 24.22 MiB | +20.49 MiB (+548.7%) |
| Flutter assets | 118.66 KiB | 1.32 MiB | +1.20 MiB |

The asset increase is primarily the Material icon font: it grows from the
tree-shaken 1,600-byte subset to the complete 1,261,080-byte font because the
dynamic interface exposes all of `package:flutter/material.dart`.

The unsigned IPA is a compression measurement archive, not an installable App
Store artifact. Reproduce the exact raw-byte report with
`./ddm_demo/tool/compare_release_size.sh`.
