#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
DEMO_ROOT="$(cd "$SCRIPT_DIR/.." >/dev/null 2>&1 && pwd)"
WORKSPACE_ROOT="$(cd "$DEMO_ROOT/.." >/dev/null 2>&1 && pwd)"
source "$SCRIPT_DIR/mini_app_mvp_config.sh"

DEFAULT_FLUTTER_ROOT="$WORKSPACE_ROOT/flutter"
FLUTTER_ROOT="${FLUTTER_ROOT:-$DEFAULT_FLUTTER_ROOT}"
FLUTTER_REVISION="ca65e673b81f382debd360b837c0359597995119"
DART_REVISION="c3c8164fe3982662b1118c56911e739644bcdcfe"
DART_SDK="$FLUTTER_ROOT/bin/cache/dart-sdk"
AOT_RUNTIME="$DART_SDK/bin/dartaotruntime"
GEN_KERNEL="$DART_SDK/bin/snapshots/gen_kernel_aot.dart.snapshot"
DART2BYTECODE="$DART_SDK/bin/snapshots/dart2bytecode.dart.snapshot"
PLATFORM="$FLUTTER_ROOT/bin/cache/artifacts/engine/common/flutter_patched_sdk/platform_strong.dill"
PACKAGES="$DEMO_ROOT/.dart_tool/package_config.json"
INTERFACE="${DYNAMIC_INTERFACE:-$DEMO_ROOT/dynamic_interface_mini_app.yaml}"
ENGINE_STAMP="$FLUTTER_ROOT/bin/cache/engine.stamp"
DART_REVISION_FILE="$DART_SDK/revision"
BUILD_DIR="$DEMO_ROOT/build/ddm"
ASSET_DIR="$DEMO_ROOT/app/assets/ddm"
MINI_APP_MODULE_DIR="$DEMO_ROOT/build/mini_app_modules"
BUILD_MODE="${1:-debug}"
RUNTIME_ID_FILE="$DEMO_ROOT/build/mini_app_runtime_id"
RUNTIME_DESCRIPTOR_FILE="$DEMO_ROOT/build/mini_app_runtime_compatibility.txt"

case "$BUILD_MODE" in
  debug)
    DART_VM_PRODUCT=false
    ;;
  release)
    DART_VM_PRODUCT=true
    ;;
  *)
    echo "Usage: $0 [debug|release]" >&2
    exit 1
    ;;
esac

HOST_DILL="$BUILD_DIR/host_no_aot_$BUILD_MODE.dill"

if [[ "$BUILD_MODE" == debug ]]; then
  ENGINE_BINARY="$FLUTTER_ROOT/bin/cache/artifacts/engine/ios/Flutter.xcframework/ios-arm64_x86_64-simulator/Flutter.framework/Flutter"
else
  ENGINE_BINARY="$FLUTTER_ROOT/bin/cache/artifacts/engine/ios-release/Flutter.xcframework/ios-arm64/Flutter.framework/Flutter"
fi

fail() {
  echo "error: $*" >&2
  exit 1
}

for required_file in \
  "$AOT_RUNTIME" \
  "$GEN_KERNEL" \
  "$DART2BYTECODE" \
  "$PLATFORM" \
  "$PACKAGES" \
  "$INTERFACE" \
  "$FLUTTER_ROOT/DEPS" \
  "$ENGINE_STAMP" \
  "$DART_REVISION_FILE"; do
  [[ -f "$required_file" ]] || fail "required file not found: $required_file"
done
[[ -f "$ENGINE_BINARY" ]] || fail "DDM Engine binary not found: $ENGINE_BINARY"

if [[ "$FLUTTER_ROOT" == "$DEFAULT_FLUTTER_ROOT" ]]; then
  SOURCE_REVISION_FILE="$WORKSPACE_ROOT/.flutter-source-revision"
  [[ -f "$SOURCE_REVISION_FILE" ]] || \
    fail "revision marker not found: $SOURCE_REVISION_FILE"
  [[ "$(<"$SOURCE_REVISION_FILE")" == "$FLUTTER_REVISION" ]] || \
    fail "Flutter source revision marker does not match $FLUTTER_REVISION"
else
  flutter_git_revision="$(git -C "$FLUTTER_ROOT" rev-parse HEAD 2>/dev/null)" || \
    fail "custom FLUTTER_ROOT must be a Git checkout at $FLUTTER_REVISION"
  [[ "$flutter_git_revision" == "$FLUTTER_REVISION" ]] || \
    fail "custom FLUTTER_ROOT is at $flutter_git_revision, expected $FLUTTER_REVISION"
fi

[[ "$(<"$ENGINE_STAMP")" == "$FLUTTER_REVISION" ]] || \
  fail "cached Engine revision does not match $FLUTTER_REVISION"
[[ "$(<"$DART_REVISION_FILE")" == "$DART_REVISION" ]] || \
  fail "cached Dart SDK revision does not match $DART_REVISION"
grep -Fq "'dart_revision': '$DART_REVISION'" "$FLUTTER_ROOT/DEPS" || \
  fail "Flutter source does not pin Dart revision $DART_REVISION"

mkdir -p "$BUILD_DIR" "$ASSET_DIR" "$MINI_APP_MODULE_DIR"

echo "Compiling DDM-aware Flutter host kernel..."
"$AOT_RUNTIME" "$GEN_KERNEL" \
  --target flutter \
  --platform "$PLATFORM" \
  --packages "$PACKAGES" \
  -Ddart.vm.profile=false \
  -Ddart.vm.product="$DART_VM_PRODUCT" \
  --no-aot \
  --no-embed-sources \
  --dynamic-interface "$INTERFACE" \
  --output "$HOST_DILL" \
  "$DEMO_ROOT/app/lib/main.dart"

hash_file() {
  shasum -a 256 "$1" | awk '{print $1}'
}

{
  printf 'schema=1\n'
  printf 'target=ios-%s-ddm\n' "$BUILD_MODE"
  printf 'flutterRevision=%s\n' "$FLUTTER_REVISION"
  printf 'dartRevision=%s\n' "$DART_REVISION"
  printf 'engineSha256=%s\n' "$(hash_file "$ENGINE_BINARY")"
  printf 'platformDillSha256=%s\n' "$(hash_file "$PLATFORM")"
  printf 'hostDillSha256=%s\n' "$(hash_file "$HOST_DILL")"
  printf 'dynamicInterfaceSha256=%s\n' "$(hash_file "$INTERFACE")"
  printf 'genKernelSha256=%s\n' "$(hash_file "$GEN_KERNEL")"
  printf 'dart2bytecodeSha256=%s\n' "$(hash_file "$DART2BYTECODE")"
  printf 'packageConfigSha256=%s\n' "$(hash_file "$PACKAGES")"
  printf 'dartVmProfile=false\n'
  printf 'dartVmProduct=%s\n' "$DART_VM_PRODUCT"
  printf 'hostApiVersion=%s\n' "$MINI_APP_HOST_API_VERSION"
} >"$RUNTIME_DESCRIPTOR_FILE"
MINI_APP_RUNTIME_ID="sha256:$(hash_file "$RUNTIME_DESCRIPTOR_FILE")"
export MINI_APP_RUNTIME_ID
printf '%s\n' "$MINI_APP_RUNTIME_ID" >"$RUNTIME_ID_FILE"
echo "Mini-app runtime compatibility ID: $MINI_APP_RUNTIME_ID"

compile_module() {
  local package_name="$1"
  local output="$2"
  local library_prefix="$3"
  local input="$DEMO_ROOT/packages/$package_name/lib/module.dart"

  [[ -f "$input" ]] || fail "module entry point not found: $input"

  echo "Compiling $package_name.bytecode..."
  "$AOT_RUNTIME" "$DART2BYTECODE" \
    --target flutter \
    --platform "$PLATFORM" \
    --packages "$PACKAGES" \
    -Ddart.vm.profile=false \
    -Ddart.vm.product="$DART_VM_PRODUCT" \
    --import-dill "$HOST_DILL" \
    --validate "$INTERFACE" \
    --bytecode-options=source-positions \
    --prefix-library-uris "$library_prefix" \
    --output "$output" \
    "$input"
}

if [[ "${BUILD_LEGACY_DDM_EXPERIMENTS:-false}" == true ]]; then
  compile_module \
    feature_hello \
    "$ASSET_DIR/feature_hello.bytecode" \
    "ddm/feature_hello"
  compile_module \
    feature_math \
    "$ASSET_DIR/feature_math.bytecode" \
    "ddm/feature_math"
  compile_module \
    feature_widget \
    "$ASSET_DIR/feature_widget.bytecode" \
    "ddm/feature_widget"
fi
compile_module \
  "$MINI_APP_HELLO_V1_MODULE_PACKAGE" \
  "$MINI_APP_MODULE_DIR/$MINI_APP_HELLO_V1_MODULE_FILE" \
  "$MINI_APP_HELLO_V1_LIBRARY_PREFIX"
compile_module \
  "$MINI_APP_HELLO_V2_MODULE_PACKAGE" \
  "$MINI_APP_MODULE_DIR/$MINI_APP_HELLO_V2_MODULE_FILE" \
  "$MINI_APP_HELLO_V2_LIBRARY_PREFIX"

(
  cd "$DEMO_ROOT"
  "$DART_SDK/bin/dart" run tool/build_mini_app_repository.dart
)

if [[ "${BUILD_LEGACY_DDM_EXPERIMENTS:-false}" == true ]]; then
  echo "Generated legacy bytecode assets:"
  for bytecode in "$ASSET_DIR"/*.bytecode; do
    shasum -a 256 "$bytecode"
  done
else
  echo "Legacy DDM experiment modules skipped."
fi

echo "Generated mini-app bytecode:"
for bytecode in "$MINI_APP_MODULE_DIR"/*.bytecode; do
  shasum -a 256 "$bytecode"
done
