#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
WORKSPACE_ROOT="$(cd "$SCRIPT_DIR/../.." >/dev/null 2>&1 && pwd)"
APP_ROOT="$SCRIPT_DIR/host"
FLUTTER_WRAPPER="$WORKSPACE_ROOT/tool/use_ios_ddm.sh"
FLUTTER_ROOT="${FLUTTER_ROOT:-$WORKSPACE_ROOT/flutter}"
ASSET_DIR="$APP_ROOT/assets/ddm"
BUILD_APP="$APP_ROOT/build/ios/iphoneos/Runner.app"
OUTPUT_ROOT="$WORKSPACE_ROOT/build/size_comparison"
MODULE_OUTPUT="$APP_ROOT/build/mini_apps/release/modules"
RELEASE_CACHE="$FLUTTER_ROOT/bin/cache/artifacts/engine/ios-release"
RELEASE_CACHE_BACKUP="$FLUTTER_ROOT/bin/cache/artifacts/engine/ios-release.standard"
STATIC_OUTPUT="$OUTPUT_ROOT/static_standard"
CONTROL_OUTPUT="$OUTPUT_ROOT/ddm_control"
FUNCTIONAL_VARIANT_NAMES=()
FUNCTIONAL_VARIANT_LABELS=()
FUNCTIONAL_VARIANT_INTERFACES=()
FUNCTIONAL_VARIANT_COMPILES_BYTECODE=()
VARIANT_NAMES=(
  static_standard
  ddm_control
)
VARIANT_OUTPUTS=(
  "$STATIC_OUTPUT"
  "$CONTROL_OUTPUT"
)

register_functional_variant() {
  local variant_name="$1"
  local label="$2"
  local interface="$3"
  local compiles_bytecode="$4"

  FUNCTIONAL_VARIANT_NAMES+=("$variant_name")
  FUNCTIONAL_VARIANT_LABELS+=("$label")
  FUNCTIONAL_VARIANT_INTERFACES+=("$interface")
  FUNCTIONAL_VARIANT_COMPILES_BYTECODE+=("$compiles_bytecode")
  VARIANT_NAMES+=("$variant_name")
  VARIANT_OUTPUTS+=("$OUTPUT_ROOT/$variant_name")
}

register_functional_variant \
  ddm_dynamic "whole Material" "$APP_ROOT/dynamic_interface.yaml" false
register_functional_variant \
  ddm_no_icons \
  "Material without Icons" \
  "$APP_ROOT/dynamic_interface_material_no_icons.yaml" \
  true
register_functional_variant \
  ddm_used_types \
  "used Material types" \
  "$APP_ROOT/dynamic_interface_material_used_types.yaml" \
  true
register_functional_variant \
  ddm_narrow "narrow Material" "$APP_ROOT/dynamic_interface_narrow.yaml" true
export FLUTTER_ROOT

fail() {
  echo "error: $*" >&2
  exit 1
}

[[ "$(uname -s)" == "Darwin" ]] || fail "iOS Release comparison requires macOS"
[[ -x "$FLUTTER_WRAPPER" ]] || fail "Flutter DDM wrapper not found: $FLUTTER_WRAPPER"
for ((variant_index = 0; variant_index < ${#FUNCTIONAL_VARIANT_NAMES[@]}; variant_index += 1)); do
  variant_name="${FUNCTIONAL_VARIANT_NAMES[$variant_index]}"
  interface="${FUNCTIONAL_VARIANT_INTERFACES[$variant_index]}"
  [[ -f "$interface" ]] || \
    fail "dynamic interface for $variant_name not found: $interface"
done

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
mkdir -p "${VARIANT_OUTPUTS[@]}"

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

compile_modules() {
  local interface="$1"
  "$WORKSPACE_ROOT/tool/mini_app.sh" build \
    --host "$APP_ROOT" \
    --module "$SCRIPT_DIR/feature_hello" \
    --module "$SCRIPT_DIR/feature_math" \
    --module "$SCRIPT_DIR/feature_widget" \
    --flutter-root "$FLUTTER_ROOT" \
    --mode release \
    --interface "$(basename "$interface")"
  local bytecode
  for bytecode in "$ASSET_DIR"/*.bytecode; do
    rm "$bytecode"
  done
  cp "$MODULE_OUTPUT"/*.bytecode "$ASSET_DIR/"
}

build_functional_ddm_variant() {
  local label="$1"
  local interface="$2"
  local output="$3"
  local compile_bytecode="$4"

  if [[ "$compile_bytecode" == true ]]; then
    echo "Compiling product-mode bytecode for $label..."
    compile_modules "$interface"
  fi

  echo "Building functional DDM Release for $label..."
  (
    cd "$APP_ROOT"
    build_release \
      lib/main.dart \
      "--extra-front-end-options=--dynamic-interface=$interface"
  )
  copy_build "$output"
  verify_bundled_engine "$output/Runner.app"
  verify_bytecode_assets "$output/Runner.app"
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
compile_modules "$APP_ROOT/dynamic_interface_material_no_icons.yaml"

echo "Building DDM size-control Release without dynamic interface..."
(
  cd "$APP_ROOT"
  build_release lib/main.dart
)
copy_build "$CONTROL_OUTPUT"
verify_bundled_engine "$CONTROL_OUTPUT/Runner.app"
verify_bytecode_assets "$CONTROL_OUTPUT/Runner.app"

for ((variant_index = 0; variant_index < ${#FUNCTIONAL_VARIANT_NAMES[@]}; variant_index += 1)); do
  build_functional_ddm_variant \
    "${FUNCTIONAL_VARIANT_LABELS[$variant_index]}" \
    "${FUNCTIONAL_VARIANT_INTERFACES[$variant_index]}" \
    "$OUTPUT_ROOT/${FUNCTIONAL_VARIANT_NAMES[$variant_index]}" \
    "${FUNCTIONAL_VARIANT_COMPILES_BYTECODE[$variant_index]}"
done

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

for variant_output in "${VARIANT_OUTPUTS[@]}"; do
  package_ipa "$variant_output"
done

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
for ((i = 0; i < ${#VARIANT_NAMES[@]}; i += 1)); do
  write_variant_metrics "${VARIANT_NAMES[$i]}" "${VARIANT_OUTPUTS[$i]}"
done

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

human_metric() {
  local variant="$1"
  local metric="$2"
  human_bytes "$(metric_value "$variant" "$metric")"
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
no_icons_app="$(metric_value ddm_no_icons app_logical_bytes)"
no_icons_ipa="$(metric_value ddm_no_icons ipa_compressed_bytes)"
no_icons_aot="$(metric_value ddm_no_icons app_aot_bytes)"
no_icons_assets="$(metric_value ddm_no_icons flutter_assets_bytes)"
no_icons_bytecode="$(metric_value ddm_no_icons bytecode_bytes)"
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
- DDM no Icons: the complete Material export surface except \`Icons\`, without a class allowlist.
- DDM used types: a library-level interface through a facade that only \`show\`s used Material types.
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

## Complete Material without Icons

| Metric | Whole Material library | Material except Icons | Difference |
|---|---:|---:|---:|
| Runner.app logical files | $(human_bytes "$dynamic_app") | $(human_bytes "$no_icons_app") | $(signed_delta "$dynamic_app" "$no_icons_app") ($(percent_delta "$dynamic_app" "$no_icons_app")) |
| Unsigned compressed IPA | $(human_bytes "$dynamic_ipa") | $(human_bytes "$no_icons_ipa") | $(signed_delta "$dynamic_ipa" "$no_icons_ipa") ($(percent_delta "$dynamic_ipa" "$no_icons_ipa")) |
| App AOT snapshot | $(human_bytes "$dynamic_aot") | $(human_bytes "$no_icons_aot") | $(signed_delta "$dynamic_aot" "$no_icons_aot") ($(percent_delta "$dynamic_aot" "$no_icons_aot")) |
| Flutter assets | $(human_bytes "$dynamic_assets") | $(human_bytes "$no_icons_assets") | $(signed_delta "$dynamic_assets" "$no_icons_assets") ($(percent_delta "$dynamic_assets" "$no_icons_assets")) |
| Dynamic bytecode | $(human_bytes "$dynamic_bytecode") | $(human_bytes "$no_icons_bytecode") | $(signed_delta "$dynamic_bytecode" "$no_icons_bytecode") |

The no-Icons variant uses an \`export 'package:flutter/material.dart' hide Icons\`
facade, so future public Material exports remain available without manually
enumerating classes. It excludes only the \`Icons\` class from the dynamic host
contract.

## Material facade showing only used types

| Metric | Material except Icons | Show used types | Exact narrow members |
|---|---:|---:|---:|
| Runner.app logical files | $(human_bytes "$no_icons_app") | $(human_metric ddm_used_types app_logical_bytes) | $(human_bytes "$narrow_app") |
| Unsigned compressed IPA | $(human_bytes "$no_icons_ipa") | $(human_metric ddm_used_types ipa_compressed_bytes) | $(human_bytes "$narrow_ipa") |
| App AOT snapshot | $(human_bytes "$no_icons_aot") | $(human_metric ddm_used_types app_aot_bytes) | $(human_bytes "$narrow_aot") |
| Flutter assets | $(human_bytes "$no_icons_assets") | $(human_metric ddm_used_types flutter_assets_bytes) | $(human_bytes "$narrow_assets") |
| Dynamic bytecode | $(human_bytes "$no_icons_bytecode") | $(human_metric ddm_used_types bytecode_bytes) | $(human_bytes "$narrow_bytecode") |

The used-type facade keeps the YAML at library granularity but replaces
\`hide Icons\` with a Dart \`show\` list. It avoids YAML member entries, while
still retaining every public member of each shown class.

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
