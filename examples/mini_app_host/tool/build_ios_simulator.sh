#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
APP_ROOT="$(cd "$SCRIPT_DIR/.." >/dev/null 2>&1 && pwd)"
WORKSPACE_ROOT="$(cd "$APP_ROOT/../.." >/dev/null 2>&1 && pwd)"
source "$SCRIPT_DIR/mini_app_mvp_config.sh"
FLUTTER_WRAPPER="$WORKSPACE_ROOT/tool/use_ios_ddm.sh"
FLUTTER_ROOT="${FLUTTER_ROOT:-$WORKSPACE_ROOT/flutter}"
INTERFACE="${DYNAMIC_INTERFACE:-$APP_ROOT/dynamic_interface_mini_app.yaml}"
DART="$FLUTTER_ROOT/bin/cache/dart-sdk/bin/dart"
MINI_APP_BASE_URL="${MINI_APP_BASE_URL:-http://127.0.0.1:8088/}"
REQUESTED_MINI_APP_RUNTIME_ID="${MINI_APP_RUNTIME_ID:-}"
MINI_APP_AUTORUN_SMOKE="${MINI_APP_AUTORUN_SMOKE:-false}"
MINI_APP_SMOKE_RUN_ID="${MINI_APP_SMOKE_RUN_ID:-}"
export FLUTTER_ROOT
export MINI_APP_DEV_SIGNING_KEY

[[ -x "$FLUTTER_WRAPPER" ]] || {
  echo "error: Flutter DDM wrapper not found: $FLUTTER_WRAPPER" >&2
  exit 1
}

"$FLUTTER_WRAPPER" apply

ddm_status="$("$FLUTTER_WRAPPER" status)"
if [[ "$ddm_status" != *'Active iOS Debug engine: DDM'* ]]; then
  echo "$ddm_status" >&2
  echo "error: iOS DDM engine is not active; run ./tool/use_ios_ddm.sh apply first" >&2
  exit 1
fi

cd "$APP_ROOT"
"$FLUTTER_WRAPPER" flutter pub get

if [[ "${SKIP_DDM_BYTECODE_BUILD:-false}" != true ]]; then
  "$WORKSPACE_ROOT/tool/mini_app.sh" build --host "$APP_ROOT" \
    --module "$WORKSPACE_ROOT/examples/mini_apps/hello_v1" \
    --module "$WORKSPACE_ROOT/examples/mini_apps/hello_v2" \
    --interface "${INTERFACE#"$APP_ROOT/"}"
fi

load_demo_versions
RUNTIME_ID_FILE="$BUILD_DIR/runtime_id"
[[ -f "$RUNTIME_ID_FILE" ]] || {
  echo "error: runtime compatibility ID not found: $RUNTIME_ID_FILE" >&2
  exit 1
}
MINI_APP_RUNTIME_ID="$(<"$RUNTIME_ID_FILE")"
if [[ -n "$REQUESTED_MINI_APP_RUNTIME_ID" && \
      "$REQUESTED_MINI_APP_RUNTIME_ID" != "$MINI_APP_RUNTIME_ID" ]]; then
  echo "error: requested runtime ID does not match generated compatibility ID" >&2
  exit 1
fi
export MINI_APP_RUNTIME_ID

"$FLUTTER_WRAPPER" flutter build ios \
  --debug \
  --simulator \
  --no-codesign \
  "--dart-define=MINI_APP_BASE_URL=$MINI_APP_BASE_URL" \
  "--dart-define=MINI_APP_RUNTIME_ID=$MINI_APP_RUNTIME_ID" \
  "--dart-define=MINI_APP_DEV_SIGNING_KEY=$MINI_APP_DEV_SIGNING_KEY" \
  "--dart-define=MINI_APP_AUTORUN_SMOKE=$MINI_APP_AUTORUN_SMOKE" \
  "--dart-define=MINI_APP_SMOKE_RUN_ID=$MINI_APP_SMOKE_RUN_ID" \
  "--dart-define=MINI_APP_HELLO_V1_VERSION=$MINI_APP_HELLO_V1_VERSION" \
  "--dart-define=MINI_APP_HELLO_V2_VERSION=$MINI_APP_HELLO_V2_VERSION" \
  "--extra-front-end-options=--dynamic-interface=$INTERFACE"

APP_BUNDLE="$APP_ROOT/build/ios/iphonesimulator/Runner.app"
[[ -d "$APP_BUNDLE" ]] || {
  echo "error: simulator app was not generated: $APP_BUNDLE" >&2
  exit 1
}

ACTIVE_FLUTTER="$FLUTTER_ROOT/bin/cache/artifacts/engine/ios/Flutter.xcframework/ios-arm64_x86_64-simulator/Flutter.framework/Flutter"
BUNDLED_FLUTTER="$APP_BUNDLE/Frameworks/Flutter.framework/Flutter"

extract_uuids() {
  dwarfdump --uuid "$1" | \
    sed -E 's/^UUID: ([^ ]+) \(([^)]+)\).*/\1 \2/' | \
    sort
}

[[ "$(extract_uuids "$ACTIVE_FLUTTER")" == "$(extract_uuids "$BUNDLED_FLUTTER")" ]] || {
  echo "error: bundled Flutter.framework does not match the active DDM engine" >&2
  exit 1
}

echo "Simulator app: $APP_BUNDLE"
echo "Install with: xcrun simctl install booted '$APP_BUNDLE'"

if [[ -n "${SIMULATOR_ID:-}" ]]; then
  xcrun simctl boot "$SIMULATOR_ID" 2>/dev/null || true
  open -a Simulator
  xcrun simctl bootstatus "$SIMULATOR_ID" -b
  xcrun simctl install "$SIMULATOR_ID" "$APP_BUNDLE"
  xcrun simctl launch "$SIMULATOR_ID" "${APP_BUNDLE_ID:-dev.flutter.ddm.ddmApp}"
fi
