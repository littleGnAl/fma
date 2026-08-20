#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
DEMO_ROOT="$(cd "$SCRIPT_DIR/.." >/dev/null 2>&1 && pwd)"
WORKSPACE_ROOT="$(cd "$DEMO_ROOT/.." >/dev/null 2>&1 && pwd)"
FLUTTER_WRAPPER="$WORKSPACE_ROOT/use_ios_ddm.sh"
FLUTTER_ROOT="${FLUTTER_ROOT:-$WORKSPACE_ROOT/flutter}"
INTERFACE="${DYNAMIC_INTERFACE:-$DEMO_ROOT/dynamic_interface.yaml}"
export FLUTTER_ROOT

[[ -x "$FLUTTER_WRAPPER" ]] || {
  echo "error: Flutter DDM wrapper not found: $FLUTTER_WRAPPER" >&2
  exit 1
}

ddm_status="$("$FLUTTER_WRAPPER" status)"
if [[ "$ddm_status" != *'Active iOS Debug engine: DDM'* ]]; then
  echo "$ddm_status" >&2
  echo "error: iOS DDM engine is not active; run ./use_ios_ddm.sh apply first" >&2
  exit 1
fi

cd "$DEMO_ROOT/app"
"$FLUTTER_WRAPPER" flutter pub get

"$SCRIPT_DIR/build_bytecode.sh"

"$FLUTTER_WRAPPER" flutter build ios \
  --debug \
  --simulator \
  --no-codesign \
  "--extra-front-end-options=--dynamic-interface=$INTERFACE"

APP_BUNDLE="$DEMO_ROOT/app/build/ios/iphonesimulator/Runner.app"
[[ -d "$APP_BUNDLE" ]] || {
  echo "error: simulator app was not generated: $APP_BUNDLE" >&2
  exit 1
}

ACTIVE_FLUTTER="$FLUTTER_ROOT/bin/cache/artifacts/engine/ios/Flutter.xcframework/ios-arm64_x86_64-simulator/Flutter.framework/Flutter"
BUNDLED_FLUTTER="$APP_BUNDLE/Frameworks/Flutter.framework/Flutter"
BUNDLED_ASSET_DIR="$APP_BUNDLE/Frameworks/App.framework/flutter_assets/assets/ddm"

extract_uuids() {
  dwarfdump --uuid "$1" | \
    sed -E 's/^UUID: ([^ ]+) \(([^)]+)\).*/\1 \2/' | \
    sort
}

[[ "$(extract_uuids "$ACTIVE_FLUTTER")" == "$(extract_uuids "$BUNDLED_FLUTTER")" ]] || {
  echo "error: bundled Flutter.framework does not match the active DDM engine" >&2
  exit 1
}

for bytecode in "$DEMO_ROOT/app/assets/ddm"/*.bytecode; do
  bundled_bytecode="$BUNDLED_ASSET_DIR/$(basename "$bytecode")"
  [[ -f "$bundled_bytecode" ]] || {
    echo "error: bytecode asset is missing from app: $bundled_bytecode" >&2
    exit 1
  }
  cmp -s "$bytecode" "$bundled_bytecode" || {
    echo "error: bundled bytecode differs from generated file: $bundled_bytecode" >&2
    exit 1
  }
done

echo "Simulator app: $APP_BUNDLE"
echo "Install with: xcrun simctl install booted '$APP_BUNDLE'"

if [[ -n "${SIMULATOR_ID:-}" ]]; then
  xcrun simctl boot "$SIMULATOR_ID" 2>/dev/null || true
  open -a Simulator
  xcrun simctl bootstatus "$SIMULATOR_ID" -b
  xcrun simctl install "$SIMULATOR_ID" "$APP_BUNDLE"
  xcrun simctl launch "$SIMULATOR_ID" "${APP_BUNDLE_ID:-dev.flutter.ddm.ddmApp}"
fi
