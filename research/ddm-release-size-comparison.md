# iOS Release DDM size comparison

> Historical measurement report. The original experiment project and its
> reproduction script have been removed. The measurements and conclusions below
> are unchanged; they are not measurements of the current MiniApp example.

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
| Runner.app logical files | 13.99 MiB | 35.84 MiB | +21.85 MiB (+156.2%) |
| Unsigned compressed IPA | 6.00 MiB | 13.30 MiB | +7.30 MiB (+121.6%) |
| Flutter Engine binary | 9.01 MiB | 9.17 MiB | +0.16 MiB (+1.8%) |
| App AOT snapshot | 3.73 MiB | 24.22 MiB | +20.49 MiB (+548.7%) |
| Flutter assets | 110.27 KiB | 1.32 MiB | +1.21 MiB (+1122.1%) |
| Dynamic bytecode (included above) | 0 B | 6.98 KiB | +6.98 KiB |

## Complete Material without Icons

`material_no_icons.dart` re-exports
`package:flutter/material.dart` with `hide Icons`. The dynamic interface exposes
that facade at library granularity, so new public Material APIs remain available
without maintaining a class/member list.

| Metric | Whole Material library | Material except Icons | Reduction |
|---|---:|---:|---:|
| Runner.app logical files | 35.84 MiB | 32.37 MiB | -3.48 MiB (-9.7%) |
| Unsigned compressed IPA | 13.30 MiB | 11.98 MiB | -1.32 MiB (-9.9%) |
| App AOT snapshot | 24.22 MiB | 21.94 MiB | -2.28 MiB (-9.4%) |
| Flutter assets | 1.32 MiB | 123.73 KiB | -1.20 MiB (-90.8%) |
| Dynamic bytecode | 6.98 KiB | 6.98 KiB | unchanged |

Hiding `Icons` recovers almost all icon-font assets, but most of the retained
framework code remains because every other Material export is still part of the
dynamic host contract. The no-Icons app is therefore still 15.83 MiB larger
than the narrow-interface app.

## Material facade showing only used types

`material_used_types.dart` uses a Dart `show` list containing the 19 Material
types currently referenced by `feature_widget`. The YAML still exposes one
library item in each section, so it has no class/member enumeration. Unlike the
precise narrow YAML, however, every public member of each shown class is part of
the dynamic interface.

| Metric | Material except Icons | Show used types | Exact narrow members |
|---|---:|---:|---:|
| Runner.app logical files | 32.37 MiB | 16.71 MiB | 16.53 MiB |
| Unsigned compressed IPA | 11.98 MiB | 6.99 MiB | 6.93 MiB |
| App AOT snapshot | 21.94 MiB | 6.28 MiB | 6.11 MiB |
| Flutter assets | 123.73 KiB | 117.48 KiB | 117.48 KiB |
| Dynamic bytecode | 6.98 KiB | 6.98 KiB | 6.98 KiB |

Compared with the complete Material-minus-Icons facade, showing only used
types reduces the app by 15.66 MiB (-48.4%), the compressed IPA by 4.99 MiB
(-41.6%), and AOT by 15.65 MiB (-71.4%). Compared with the exact member-level
narrow interface, the show-list facade costs only 0.17 MiB app/AOT and 0.06 MiB
compressed IPA. Both have the same 1,380-byte Material icon font and the same
7,144-byte module set.

This suggests that constraining the exported class set recovers nearly all of
the available tree-shaking for this module. Restricting individual members of
those selected classes provides a smaller additional saving.

## Narrow Material interface

The narrow interface exposes only the Flutter types, constructors, fields, and
methods referenced by `feature_widget`. Constructor-bearing Widget classes are
authorized at class level, while `Colors`, `MainAxisSize`, and
`MaterialColor.shade50` are reduced to the exact members used. It compiles the
same 7,144-byte module set successfully. This follows the
[official dynamic-interface format](https://github.com/dart-lang/sdk/blob/main/pkg/vm/dynamic_interface.md),
where a class item exposes all public members while a class-member item exposes
only one member.

| Metric | Whole Material library | Used APIs only | Reduction |
|---|---:|---:|---:|
| Runner.app logical files | 35.84 MiB | 16.53 MiB | -19.31 MiB (-53.9%) |
| Unsigned compressed IPA | 13.30 MiB | 6.93 MiB | -6.36 MiB (-47.9%) |
| App AOT snapshot | 24.22 MiB | 6.11 MiB | -18.11 MiB (-74.8%) |
| Flutter assets | 1.32 MiB | 117.48 KiB | -1.20 MiB (-91.3%) |
| Dynamic bytecode | 6.98 KiB | 6.98 KiB | unchanged |

Compared with the non-DDM static baseline, the optimized DDM app is 2.54 MiB
larger (+18.2%), and its compressed unsigned IPA is 0.93 MiB larger (+15.5%).
The remaining fixed and retained-code costs are therefore much smaller than
the whole-library result, but they do not disappear.

The narrow interface was also validated in the iOS Simulator: both logic
modules and the bytecode-defined StatelessWidget loaded, and the
bytecode-defined StatefulWidget counter updated from 0 to 1.

The static baseline uses the standard Release Engine and links equivalent
feature behavior directly into AOT. It contains no `.bytecode` files.

For a more focused tree-shaking check, the DDM control and functional DDM build
use the same DDM Engine, host source, loader, and bytecode. The only build
difference is `--dynamic-interface`:

| DDM-only metric | Without interface | With interface | Difference |
|---|---:|---:|---:|
| App AOT snapshot | 3.73 MiB | 24.22 MiB | +20.49 MiB (+548.7%) |
| Flutter assets | 117.48 KiB | 1.32 MiB | +1.20 MiB |

The broad-interface asset increase is primarily the Material icon font. Its
measured sizes are 1,261,080 bytes with whole Material, 7,776 bytes with the
no-Icons facade, and 1,380 bytes with the narrow interface. The facade excludes
the `Icons` constant catalog, while other retained Material implementations can
still retain a small number of glyphs.

The unsigned IPA is a compression measurement archive, not an installable App
Store artifact. The original reproduction script is no longer part of this
repository; this file preserves the historical results.

## Retained experiment observation

The original experiment also distinguished Material calls through a dynamic
receiver from ordinary static calls and inheritance. These are separate
capabilities; the measurements above do not establish support for arbitrary
dynamic dispatch.
