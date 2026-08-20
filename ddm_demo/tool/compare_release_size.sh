#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
DEMO_ROOT="$(cd "$SCRIPT_DIR/.." >/dev/null 2>&1 && pwd)"
WORKSPACE_ROOT="$(cd "$DEMO_ROOT/.." >/dev/null 2>&1 && pwd)"
APP_ROOT="$DEMO_ROOT/app"
FLUTTER_WRAPPER="$WORKSPACE_ROOT/use_ios_ddm.sh"
FLUTTER_ROOT="${FLUTTER_ROOT:-$WORKSPACE_ROOT/flutter}"
INTERFACE="$DEMO_ROOT/dynamic_interface.yaml"
NARROW_INTERFACE="$DEMO_ROOT/dynamic_interface_narrow.yaml"
ASSET_DIR="$APP_ROOT/assets/ddm"
BUILD_APP="$APP_ROOT/build/ios/iphoneos/Runner.app"
OUTPUT_ROOT="$DEMO_ROOT/build/size_comparison"
RELEASE_CACHE="$FLUTTER_ROOT/bin/cache/artifacts/engine/ios-release"
RELEASE_CACHE_BACKUP="$FLUTTER_ROOT/bin/cache/artifacts/engine/ios-release.standard"
STATIC_OUTPUT="$OUTPUT_ROOT/static_standard"
CONTROL_OUTPUT="$OUTPUT_ROOT/ddm_control"
DYNAMIC_OUTPUT="$OUTPUT_ROOT/ddm_dynamic"
NARROW_OUTPUT="$OUTPUT_ROOT/ddm_narrow"
export FLUTTER_ROOT

fail() {
  echo "error: $*" >&2
  exit 1
}

[[ "$(uname -s)" == "Darwin" ]] || fail "iOS Release comparison requires macOS"
[[ -x "$FLUTTER_WRAPPER" ]] || fail "Flutter DDM wrapper not found: $FLUTTER_WRAPPER"
[[ -f "$INTERFACE" ]] || fail "dynamic interface not found: $INTERFACE"
[[ -f "$NARROW_INTERFACE" ]] || fail "narrow dynamic interface not found: $NARROW_INTERFACE"

shopt -s nullglob
hidden_asset_dir="$(mktemp -d "${TMPDIR:-/tmp}/flutter-ddm-bytecode.XXXXXX")"
package_dir="$(mktemp -d "${TMPDIR:-/tmp}/flutter-ddm-package.XXXXXX")"
assets_are_hidden=false
initial_release_ddm=false

if "$FLUTTER_WRAPPER" is-release-ddm; then
  initial_release_ddm=true
fi

restore_assets() {
  local hidden_assets=("$hidden_asset_dir"/*.bytecode)
  if ((${#hidden_assets[@]} > 0)); then
    mv "${hidden_assets[@]}" "$ASSET_DIR/"
  fi
  assets_are_hidden=false
}

release_is_ddm() {
  "$FLUTTER_WRAPPER" is-release-ddm
}

cleanup() {
  if [[ "$assets_are_hidden" == true ]]; then
    restore_assets
  fi

  if [[ "$initial_release_ddm" == true ]]; then
    if ! release_is_ddm; then
      "$FLUTTER_WRAPPER" apply-release
    fi
  elif release_is_ddm || \
      [[ ! -d "$RELEASE_CACHE" && -d "$RELEASE_CACHE_BACKUP" ]]; then
    "$FLUTTER_WRAPPER" restore-release
  fi

  rm -rf "$hidden_asset_dir" "$package_dir"
}
trap cleanup EXIT

if [[ "$initial_release_ddm" == true ]]; then
  "$FLUTTER_WRAPPER" restore-release
fi

if release_is_ddm || [[ ! -d "$RELEASE_CACHE" ]]; then
  fail "the static baseline requires the standard iOS Release engine"
fi

rm -rf "$OUTPUT_ROOT"
mkdir -p "$STATIC_OUTPUT" "$CONTROL_OUTPUT" "$DYNAMIC_OUTPUT" "$NARROW_OUTPUT"

copy_build() {
  local destination="$1"
  [[ -d "$BUILD_APP" ]] || fail "Release app was not generated: $BUILD_APP"
  ditto "$BUILD_APP" "$destination/Runner.app"
}

verify_bundled_engine() {
  local app_bundle="$1"
  local active_engine="$FLUTTER_ROOT/bin/cache/artifacts/engine/ios-release/Flutter.xcframework/ios-arm64/Flutter.framework/Flutter"
  local bundled_engine="$app_bundle/Frameworks/Flutter.framework/Flutter"
  [[ -f "$active_engine" ]] || fail "active Release engine is missing: $active_engine"
  [[ -f "$bundled_engine" ]] || fail "bundled Release engine is missing: $bundled_engine"
  local active_uuid
  local bundled_uuid
  active_uuid="$(dwarfdump --uuid "$active_engine" | awk '{print $2, $3}')"
  bundled_uuid="$(dwarfdump --uuid "$bundled_engine" | awk '{print $2, $3}')"
  [[ "$active_uuid" == "$bundled_uuid" ]] || \
    fail "bundled Flutter.framework UUID does not match the active Release engine"
  [[ "$(lipo -archs "$bundled_engine")" == arm64 ]] || \
    fail "bundled Release engine is not arm64"
}

verify_bytecode_assets() {
  local app_bundle="$1"
  local bundled_dir="$app_bundle/Frameworks/App.framework/flutter_assets/assets/ddm"
  local bytecode
  for bytecode in "$ASSET_DIR"/*.bytecode; do
    local bundled="$bundled_dir/$(basename "$bytecode")"
    [[ -f "$bundled" ]] || fail "bytecode is missing from Release app: $bundled"
    cmp -s "$bytecode" "$bundled" || fail "bundled bytecode differs: $bundled"
  done
}

build_release() {
  local target="$1"
  shift
  "$FLUTTER_WRAPPER" flutter clean
  "$FLUTTER_WRAPPER" flutter pub get
  "$FLUTTER_WRAPPER" flutter build ios \
    --release \
    --no-codesign \
    --target "$target" \
    "$@"
}

echo "Building standard static Release baseline..."
bytecode_assets=("$ASSET_DIR"/*.bytecode)
if ((${#bytecode_assets[@]} > 0)); then
  mv "${bytecode_assets[@]}" "$hidden_asset_dir/"
  assets_are_hidden=true
fi
(
  cd "$APP_ROOT"
  build_release lib/main_static.dart
)
copy_build "$STATIC_OUTPUT"
verify_bundled_engine "$STATIC_OUTPUT/Runner.app"
if find "$STATIC_OUTPUT/Runner.app" -type f -name '*.bytecode' | grep -q .; then
  fail "the static baseline unexpectedly contains bytecode"
fi
restore_assets

echo "Installing and validating the iOS Release DDM engine..."
"$FLUTTER_WRAPPER" apply-release
release_is_ddm || fail "iOS Release DDM engine did not become active"

echo "Compiling product-mode bytecode..."
"$SCRIPT_DIR/build_bytecode.sh" release

echo "Building DDM size-control Release without dynamic interface..."
(
  cd "$APP_ROOT"
  build_release lib/main.dart
)
copy_build "$CONTROL_OUTPUT"
verify_bundled_engine "$CONTROL_OUTPUT/Runner.app"
verify_bytecode_assets "$CONTROL_OUTPUT/Runner.app"

echo "Building functional DDM Release with dynamic interface..."
(
  cd "$APP_ROOT"
  build_release \
    lib/main.dart \
    "--extra-front-end-options=--dynamic-interface=$INTERFACE"
)
copy_build "$DYNAMIC_OUTPUT"
verify_bundled_engine "$DYNAMIC_OUTPUT/Runner.app"
verify_bytecode_assets "$DYNAMIC_OUTPUT/Runner.app"

echo "Compiling product-mode bytecode against the narrow interface..."
DYNAMIC_INTERFACE="$NARROW_INTERFACE" "$SCRIPT_DIR/build_bytecode.sh" release

echo "Building functional DDM Release with the narrow interface..."
(
  cd "$APP_ROOT"
  build_release \
    lib/main.dart \
    "--extra-front-end-options=--dynamic-interface=$NARROW_INTERFACE"
)
copy_build "$NARROW_OUTPUT"
verify_bundled_engine "$NARROW_OUTPUT/Runner.app"
verify_bytecode_assets "$NARROW_OUTPUT/Runner.app"

package_ipa() {
  local variant_dir="$1"
  rm -rf "$package_dir/Payload"
  mkdir -p "$package_dir/Payload"
  ditto "$variant_dir/Runner.app" "$package_dir/Payload/Runner.app"
  (
    cd "$package_dir"
    ditto -c -k --sequesterRsrc --keepParent Payload "$variant_dir/Runner-unsigned.ipa"
  )
}

package_ipa "$STATIC_OUTPUT"
package_ipa "$CONTROL_OUTPUT"
package_ipa "$DYNAMIC_OUTPUT"
package_ipa "$NARROW_OUTPUT"

path_bytes() {
  local path="$1"
  if [[ -f "$path" ]]; then
    stat -f '%z' "$path"
  elif [[ -d "$path" ]]; then
    find "$path" -type f -exec stat -f '%z' {} + | awk '{total += $1} END {print total + 0}'
  else
    echo 0
  fi
}

bytecode_bytes() {
  local app_bundle="$1"
  find "$app_bundle" -type f -name '*.bytecode' -exec stat -f '%z' {} + | \
    awk '{total += $1} END {print total + 0}'
}

write_variant_metrics() {
  local name="$1"
  local variant_dir="$2"
  local app="$variant_dir/Runner.app"
  local assets="$app/Frameworks/App.framework/flutter_assets"
  printf '%s,%s,%s\n' "$name" app_logical_bytes "$(path_bytes "$app")" >>"$OUTPUT_ROOT/results.csv"
  printf '%s,%s,%s\n' "$name" ipa_compressed_bytes "$(path_bytes "$variant_dir/Runner-unsigned.ipa")" >>"$OUTPUT_ROOT/results.csv"
  printf '%s,%s,%s\n' "$name" runner_executable_bytes "$(path_bytes "$app/Runner")" >>"$OUTPUT_ROOT/results.csv"
  printf '%s,%s,%s\n' "$name" app_aot_bytes "$(path_bytes "$app/Frameworks/App.framework/App")" >>"$OUTPUT_ROOT/results.csv"
  printf '%s,%s,%s\n' "$name" flutter_engine_bytes "$(path_bytes "$app/Frameworks/Flutter.framework/Flutter")" >>"$OUTPUT_ROOT/results.csv"
  printf '%s,%s,%s\n' "$name" flutter_assets_bytes "$(path_bytes "$assets")" >>"$OUTPUT_ROOT/results.csv"
  printf '%s,%s,%s\n' "$name" bytecode_bytes "$(bytecode_bytes "$app")" >>"$OUTPUT_ROOT/results.csv"
}

printf 'variant,metric,bytes\n' >"$OUTPUT_ROOT/results.csv"
write_variant_metrics static_standard "$STATIC_OUTPUT"
write_variant_metrics ddm_control "$CONTROL_OUTPUT"
write_variant_metrics ddm_dynamic "$DYNAMIC_OUTPUT"
write_variant_metrics ddm_narrow "$NARROW_OUTPUT"

metric_value() {
  local variant="$1"
  local metric="$2"
  awk -F, -v variant="$variant" -v metric="$metric" \
    '$1 == variant && $2 == metric {print $3}' "$OUTPUT_ROOT/results.csv"
}

human_bytes() {
  awk -v bytes="$1" 'BEGIN {
    split("B KiB MiB GiB", units, " ");
    unit = 1;
    while (bytes >= 1024 && unit < 4) { bytes /= 1024; unit += 1; }
    printf "%.2f %s", bytes, units[unit];
  }'
}

signed_delta() {
  local baseline="$1"
  local candidate="$2"
  awk -v baseline="$baseline" -v candidate="$candidate" \
    'BEGIN {delta = candidate - baseline; printf "%+.2f MiB", delta / 1048576}'
}

percent_delta() {
  local baseline="$1"
  local candidate="$2"
  awk -v baseline="$baseline" -v candidate="$candidate" \
    'BEGIN {if (baseline == 0) print "n/a"; else printf "%+.1f%%", (candidate - baseline) * 100 / baseline}'
}

static_app="$(metric_value static_standard app_logical_bytes)"
dynamic_app="$(metric_value ddm_dynamic app_logical_bytes)"
static_ipa="$(metric_value static_standard ipa_compressed_bytes)"
dynamic_ipa="$(metric_value ddm_dynamic ipa_compressed_bytes)"
static_engine="$(metric_value static_standard flutter_engine_bytes)"
dynamic_engine="$(metric_value ddm_dynamic flutter_engine_bytes)"
static_aot="$(metric_value static_standard app_aot_bytes)"
control_aot="$(metric_value ddm_control app_aot_bytes)"
dynamic_aot="$(metric_value ddm_dynamic app_aot_bytes)"
control_assets="$(metric_value ddm_control flutter_assets_bytes)"
dynamic_assets="$(metric_value ddm_dynamic flutter_assets_bytes)"
dynamic_bytecode="$(metric_value ddm_dynamic bytecode_bytes)"
narrow_app="$(metric_value ddm_narrow app_logical_bytes)"
narrow_ipa="$(metric_value ddm_narrow ipa_compressed_bytes)"
narrow_aot="$(metric_value ddm_narrow app_aot_bytes)"
narrow_assets="$(metric_value ddm_narrow flutter_assets_bytes)"
narrow_bytecode="$(metric_value ddm_narrow bytecode_bytes)"

cat >"$OUTPUT_ROOT/report.md" <<EOF
# iOS Release DDM size comparison

- Flutter/Engine revision: \`ca65e673b81f382debd360b837c0359597995119\`
- Dart revision: \`c3c8164fe3982662b1118c56911e739644bcdcfe\`
- Build: iOS arm64 Release, \`--no-codesign\`
- Static baseline: standard Engine, equivalent features linked into AOT, no bytecode assets.
- DDM control: DDM Engine and bytecode, but no dynamic interface; size attribution only.
- DDM dynamic: DDM Engine, dynamic interface, and bytecode; the functional DDM package.
- DDM narrow: same functional DDM app with only the Material classes it uses exposed.

| Metric | Static baseline | DDM dynamic | Difference |
|---|---:|---:|---:|
| Runner.app logical files | $(human_bytes "$static_app") | $(human_bytes "$dynamic_app") | $(signed_delta "$static_app" "$dynamic_app") ($(percent_delta "$static_app" "$dynamic_app")) |
| Unsigned compressed IPA | $(human_bytes "$static_ipa") | $(human_bytes "$dynamic_ipa") | $(signed_delta "$static_ipa" "$dynamic_ipa") ($(percent_delta "$static_ipa" "$dynamic_ipa")) |
| Flutter Engine binary | $(human_bytes "$static_engine") | $(human_bytes "$dynamic_engine") | $(signed_delta "$static_engine" "$dynamic_engine") ($(percent_delta "$static_engine" "$dynamic_engine")) |
| App AOT snapshot | $(human_bytes "$static_aot") | $(human_bytes "$dynamic_aot") | $(signed_delta "$static_aot" "$dynamic_aot") ($(percent_delta "$static_aot" "$dynamic_aot")) |
| Flutter assets | $(human_bytes "$(metric_value static_standard flutter_assets_bytes)") | $(human_bytes "$dynamic_assets") | $(signed_delta "$(metric_value static_standard flutter_assets_bytes)" "$dynamic_assets") ($(percent_delta "$(metric_value static_standard flutter_assets_bytes)" "$dynamic_assets")) |
| Dynamic bytecode (included above) | 0 B | $(human_bytes "$dynamic_bytecode") | +$(human_bytes "$dynamic_bytecode") |

## Tree-shaking control

With the DDM Engine, host source, loader, and bytecode held constant, adding only
\`--dynamic-interface\` changes the App AOT snapshot from
$(human_bytes "$control_aot") to $(human_bytes "$dynamic_aot"):
$(signed_delta "$control_aot" "$dynamic_aot") ($(percent_delta "$control_aot" "$dynamic_aot")).
The same flag changes Flutter assets from $(human_bytes "$control_assets") to
$(human_bytes "$dynamic_assets"): $(signed_delta "$control_assets" "$dynamic_assets")
($(percent_delta "$control_assets" "$dynamic_assets")), primarily because the
complete Material icon font can no longer be tree-shaken.

## Narrow-interface optimization

| Metric | Whole Material library | Used APIs only | Difference |
|---|---:|---:|---:|
| Runner.app logical files | $(human_bytes "$dynamic_app") | $(human_bytes "$narrow_app") | $(signed_delta "$dynamic_app" "$narrow_app") ($(percent_delta "$dynamic_app" "$narrow_app")) |
| Unsigned compressed IPA | $(human_bytes "$dynamic_ipa") | $(human_bytes "$narrow_ipa") | $(signed_delta "$dynamic_ipa" "$narrow_ipa") ($(percent_delta "$dynamic_ipa" "$narrow_ipa")) |
| App AOT snapshot | $(human_bytes "$dynamic_aot") | $(human_bytes "$narrow_aot") | $(signed_delta "$dynamic_aot" "$narrow_aot") ($(percent_delta "$dynamic_aot" "$narrow_aot")) |
| Flutter assets | $(human_bytes "$dynamic_assets") | $(human_bytes "$narrow_assets") | $(signed_delta "$dynamic_assets" "$narrow_assets") ($(percent_delta "$dynamic_assets" "$narrow_assets")) |
| Dynamic bytecode | $(human_bytes "$dynamic_bytecode") | $(human_bytes "$narrow_bytecode") | $(signed_delta "$dynamic_bytecode" "$narrow_bytecode") |

Raw byte counts are in \`results.csv\`. Both \`Runner.app\` and
\`Runner-unsigned.ipa\` include the bytecode for DDM variants. The IPA is an
unsigned measurement archive, not an installable App Store artifact.
EOF

cat "$OUTPUT_ROOT/report.md"
echo "Raw results: $OUTPUT_ROOT/results.csv"
