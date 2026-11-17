#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
APP_ROOT="$(cd "$SCRIPT_DIR/.." >/dev/null 2>&1 && pwd)"
WORKSPACE_ROOT="$(cd "$APP_ROOT/../.." >/dev/null 2>&1 && pwd)"
FLUTTER_ROOT="${FLUTTER_ROOT:-$WORKSPACE_ROOT/flutter}"
DART="$FLUTTER_ROOT/bin/cache/dart-sdk/bin/dart"
source "$SCRIPT_DIR/mini_app_mvp_config.sh"
export FLUTTER_ROOT
export PUB_HOSTED_URL="${PUB_HOSTED_URL:-https://pub.flutter-io.cn}"

SERVER_PORT="${MINI_APP_DEMO_PORT:-8088}"
if [[ ! "$SERVER_PORT" =~ ^[0-9]{1,5}$ ]] || \
    (( 10#$SERVER_PORT < 1 || 10#$SERVER_PORT > 65535 )); then
  echo "error: MINI_APP_DEMO_PORT must be between 1 and 65535" >&2
  exit 1
fi
SERVER_PORT="$((10#$SERVER_PORT))"
SIMULATOR_LIST="$(xcrun simctl list devices available)"
ACTIVE_SIMULATOR_ID="${SIMULATOR_ID:-}"
if [[ -z "$ACTIVE_SIMULATOR_ID" ]]; then
  ACTIVE_SIMULATOR_ID="$(
    awk -F '[()]' '/\(Booted\)/ {print $2; exit}' <<<"$SIMULATOR_LIST"
  )"
  if [[ -z "$ACTIVE_SIMULATOR_ID" ]]; then
    ACTIVE_SIMULATOR_ID="$(
      awk -F '[()]' '/\(Shutdown\)/ {print $2; exit}' <<<"$SIMULATOR_LIST"
    )"
  fi
fi
[[ -n "$ACTIVE_SIMULATOR_ID" ]] || {
  echo "error: no available iOS Simulator; install one in Xcode or set SIMULATOR_ID" >&2
  exit 1
}
grep -Fq "($ACTIVE_SIMULATOR_ID)" <<<"$SIMULATOR_LIST" || {
  echo "error: SIMULATOR_ID does not identify an available iOS Simulator" >&2
  exit 1
}

cd "$WORKSPACE_ROOT"
"$WORKSPACE_ROOT/tool/use_ios_ddm.sh" apply
"$WORKSPACE_ROOT/tool/mini_app.sh" build --host "$APP_ROOT" \
  --module "$WORKSPACE_ROOT/examples/mini_apps/example_a_v1" \
  --module "$WORKSPACE_ROOT/examples/mini_apps/example_a_v2" \
  --module "$WORKSPACE_ROOT/examples/mini_apps/example_b"
load_demo_versions

SERVER_LOG="$(mktemp "${TMPDIR:-/tmp}/mini-app-demo-server.XXXXXX")"
SERVER_PID=""
cleanup() {
  if [[ -n "$SERVER_PID" ]]; then
    kill "$SERVER_PID" 2>/dev/null || true
    wait "$SERVER_PID" 2>/dev/null || true
  fi
  rm -f "$SERVER_LOG"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

"$DART" run "$WORKSPACE_ROOT/pkgs/mini_app_server/bin/mini_app_server.dart" \
  --repository "$BUILD_DIR/repository" \
  --port "$SERVER_PORT" \
  >"$SERVER_LOG" 2>&1 &
SERVER_PID="$!"

server_ready=false
for _ in {1..100}; do
  kill -0 "$SERVER_PID" 2>/dev/null || break
  if grep -Fq "READY http://127.0.0.1:$SERVER_PORT/" "$SERVER_LOG" && \
      curl --max-time 2 -fsS "http://127.0.0.1:$SERVER_PORT/health" >/dev/null; then
    server_ready=true
    break
  fi
  sleep 0.1
done
if [[ "$server_ready" != true ]]; then
  cat "$SERVER_LOG" >&2
  echo "error: demo server could not start; check MINI_APP_DEMO_PORT ($SERVER_PORT)" >&2
  exit 1
fi

curl --max-time 5 -fsS -X POST \
  "http://127.0.0.1:$SERVER_PORT/_admin/example_a/active?version=$MINI_APP_EXAMPLE_A_V1_VERSION" \
  >/dev/null
curl --max-time 5 -fsS -X POST \
  "http://127.0.0.1:$SERVER_PORT/_admin/example_b/active?version=$MINI_APP_EXAMPLE_B_VERSION" \
  >/dev/null

MINI_APP_BASE_URL="http://127.0.0.1:$SERVER_PORT/" \
MINI_APP_AUTORUN_SMOKE=false \
MINI_APP_SMOKE_RUN_ID= \
SKIP_DDM_BYTECODE_BUILD=true \
SIMULATOR_ID="$ACTIVE_SIMULATOR_ID" \
  "$SCRIPT_DIR/build_ios_simulator.sh"

echo "MiniApp Example is running: Example A $MINI_APP_EXAMPLE_A_V1_VERSION + Example B $MINI_APP_EXAMPLE_B_VERSION"
echo "Simulator: $ACTIVE_SIMULATOR_ID"
echo "Server: http://127.0.0.1:$SERVER_PORT/ (log: $SERVER_LOG)"
echo "Keep this terminal running for downloads and publishing. Press Ctrl-C to stop the server and test the app offline."
wait "$SERVER_PID"
