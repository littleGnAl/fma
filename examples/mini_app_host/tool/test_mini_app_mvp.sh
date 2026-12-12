#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
APP_ROOT="$(cd "$SCRIPT_DIR/.." >/dev/null 2>&1 && pwd)"
WORKSPACE_ROOT="$(cd "$APP_ROOT/../.." >/dev/null 2>&1 && pwd)"
export FLUTTER_ROOT="${FLUTTER_ROOT:-$WORKSPACE_ROOT/flutter}"
DART="$FLUTTER_ROOT/bin/cache/dart-sdk/bin/dart"
DDM_WRAPPER="$WORKSPACE_ROOT/tool/use_ios_ddm.sh"
source "$SCRIPT_DIR/mini_app_mvp_config.sh"
REPOSITORY="$BUILD_DIR/repository"

export PUB_HOSTED_URL="${PUB_HOSTED_URL:-https://pub.flutter-io.cn}"

cd "$WORKSPACE_ROOT"
"$DDM_WRAPPER" apply
"$WORKSPACE_ROOT/tool/test.sh"
"$WORKSPACE_ROOT/tool/mini_app.sh" build --host "$APP_ROOT" \
  --module "$WORKSPACE_ROOT/examples/mini_apps/example_a_v1" \
  --module "$WORKSPACE_ROOT/examples/mini_apps/example_a_v2" \
  --module "$WORKSPACE_ROOT/examples/mini_apps/example_b"
load_demo_versions

RUNTIME_ID="$(<"$BUILD_DIR/runtime_id")"
[[ "$RUNTIME_ID" =~ ^sha256:[0-9a-f]{64}$ ]] || {
  echo "error: generated runtime ID is not a SHA-256 fingerprint" >&2
  exit 1
}
EXPECTED_RUNTIME_ID="sha256:$(
  shasum -a 256 "$BUILD_DIR/runtime_compatibility.txt" |
    awk '{print $1}'
)"
[[ "$RUNTIME_ID" == "$EXPECTED_RUNTIME_ID" ]] || {
  echo "error: runtime ID does not match its compatibility descriptor" >&2
  exit 1
}

for release in "example_a:$MINI_APP_EXAMPLE_A_V1_VERSION" \
    "example_a:$MINI_APP_EXAMPLE_A_V2_VERSION" "example_b:$MINI_APP_EXAMPLE_B_VERSION"; do
  app_id="${release%%:*}"
  version="${release#*:}"
  package="$(find "$REPOSITORY/packages" -maxdepth 1 -type f \
    -name "$app_id-$version-*.fma" -print -quit)"
  [[ -n "$package" ]] || {
    echo "error: mini-app package was not generated for $app_id $version" >&2
    exit 1
  }
done

SERVER_PORT="${MINI_APP_TEST_PORT:-18088}"
SERVER_LOG="$(mktemp "${TMPDIR:-/tmp}/mini-app-server.XXXXXX")"
SERVER_PID=""
APP_LAUNCHED=false
ACTIVE_SIMULATOR_ID=""

cleanup() {
  if [[ "$APP_LAUNCHED" == true && -n "$ACTIVE_SIMULATOR_ID" ]]; then
    xcrun simctl terminate \
      "$ACTIVE_SIMULATOR_ID" \
      dev.flutter.ddm.ddmApp \
      >/dev/null 2>&1 || true
  fi
  if [[ -n "$SERVER_PID" ]]; then
    kill "$SERVER_PID" 2>/dev/null || true
    wait "$SERVER_PID" 2>/dev/null || true
  fi
  rm -f "$SERVER_LOG"
}
trap cleanup EXIT

"$DART" run "$WORKSPACE_ROOT/pkgs/mini_app_server/bin/mini_app_server.dart" \
  --repository "$REPOSITORY" \
  --port "$SERVER_PORT" \
  >"$SERVER_LOG" 2>&1 &
SERVER_PID="$!"

server_ready=false
for _ in {1..50}; do
  kill -0 "$SERVER_PID" 2>/dev/null || break
  if grep -Fq "READY http://127.0.0.1:$SERVER_PORT/" "$SERVER_LOG" && \
      curl --max-time 2 -fsS "http://127.0.0.1:$SERVER_PORT/health" \
      >/dev/null 2>&1; then
    server_ready=true
    break
  fi
  sleep 0.1
done
if [[ "$server_ready" != true ]]; then
  sed -n '1,120p' "$SERVER_LOG" >&2
  echo "error: mini-app repository server did not become ready" >&2
  exit 1
fi

release_metadata() {
  curl -fsS "http://127.0.0.1:$SERVER_PORT/releases/example_a.json"
}

UNPUBLISHED_STATUS="$(curl -sS -o /dev/null -w '%{http_code}' \
  "http://127.0.0.1:$SERVER_PORT/releases/example_a.json")"
[[ "$UNPUBLISHED_STATUS" == 404 ]] || {
  echo "error: the repository published a version before an explicit request" >&2
  exit 1
}
EXAMPLE_B_UNPUBLISHED_STATUS="$(curl -sS -o /dev/null -w '%{http_code}' \
  "http://127.0.0.1:$SERVER_PORT/releases/example_b.json")"
[[ "$EXAMPLE_B_UNPUBLISHED_STATUS" == 404 ]] || {
  echo "error: example_b was published before an explicit request" >&2
  exit 1
}
curl -fsS -X POST \
  "http://127.0.0.1:$SERVER_PORT/_admin/example_b/active?version=$MINI_APP_EXAMPLE_B_VERSION" \
  >/dev/null
curl -fsS -X POST \
  "http://127.0.0.1:$SERVER_PORT/_admin/example_a/active?version=$MINI_APP_EXAMPLE_A_V1_VERSION" \
  >/dev/null
RELEASE_METADATA="$(release_metadata)"
grep -Fq "\"version\":\"$MINI_APP_EXAMPLE_A_V1_VERSION\"" \
  <<<"$RELEASE_METADATA"
grep -Fq "\"runtimeId\":\"$RUNTIME_ID\"" <<<"$RELEASE_METADATA"

SMOKE_RUN_ID="mvp-$(date +%s)-$$"
MINI_APP_BASE_URL="http://127.0.0.1:$SERVER_PORT/" \
MINI_APP_AUTORUN_SMOKE=true \
MINI_APP_SMOKE_RUN_ID="$SMOKE_RUN_ID" \
DYNAMIC_INTERFACE="$APP_ROOT/dynamic_interface_mini_app.yaml" \
SIMULATOR_ID= \
SKIP_DDM_BYTECODE_BUILD=true \
  "$SCRIPT_DIR/build_ios_simulator.sh"

APP_BUNDLE="$APP_ROOT/build/ios/iphonesimulator/Runner.app"
BUNDLED_MINI_APP_CODE="$(
  find "$APP_BUNDLE" -type f \
    \( -name '*.bytecode' -o -name '*.fma' \) \
    -print -quit
)"
if [[ -n "$BUNDLED_MINI_APP_CODE" ]]; then
  echo "error: downloadable mini-app code was bundled in Runner.app" >&2
  exit 1
fi

ACTIVE_SIMULATOR_ID="${SIMULATOR_ID:-}"
if [[ -z "$ACTIVE_SIMULATOR_ID" ]]; then
  SIMULATOR_LIST="$(xcrun simctl list devices available)"
  ACTIVE_SIMULATOR_ID="$(
    awk -F '[()]' '/\(Booted\)/ {print $2; exit}' <<<"$SIMULATOR_LIST"
  )"
fi
if [[ -z "$ACTIVE_SIMULATOR_ID" ]]; then
  ACTIVE_SIMULATOR_ID="$(
    awk -F '[()]' '/\(Shutdown\)/ {print $2; exit}' <<<"$SIMULATOR_LIST"
  )"
fi
[[ -n "$ACTIVE_SIMULATOR_ID" ]] || {
  echo "error: no available iOS Simulator was found" >&2
  exit 1
}

xcrun simctl boot "$ACTIVE_SIMULATOR_ID" >/dev/null 2>&1 || true
xcrun simctl bootstatus "$ACTIVE_SIMULATOR_ID" -b
xcrun simctl install "$ACTIVE_SIMULATOR_ID" "$APP_BUNDLE"

wait_for_smoke_marker() {
  local expected_marker="$1"
  local log_output=""
  for _ in {1..120}; do
    log_output="$(
      xcrun simctl spawn "$ACTIVE_SIMULATOR_ID" log show \
        --style compact \
        --last 5m \
        --predicate 'process == "Runner"' \
        2>/dev/null || true
    )"
    if grep -Fq "$expected_marker" <<<"$log_output"; then
      echo "$expected_marker"
      return 0
    fi
    if grep -Fq "MINI_APP_MVP_SMOKE_FAIL run=$SMOKE_RUN_ID" \
        <<<"$log_output"; then
      grep -F "MINI_APP_MVP_SMOKE_FAIL run=$SMOKE_RUN_ID" \
        <<<"$log_output" >&2
      return 1
    fi
    sleep 0.5
  done
  grep -F "run=$SMOKE_RUN_ID" <<<"$log_output" >&2 || true
  echo "error: timed out waiting for $expected_marker" >&2
  return 1
}

run_smoke_phase() {
  local phase="$1"
  local version="$2"
  local code_version="$3"
  local container
  container="$(xcrun simctl get_app_container \
    "$ACTIVE_SIMULATOR_ID" dev.flutter.ddm.ddmApp data)"
  python3 - "$container/tmp/mini_app_smoke.json" \
    "$phase" "$version" "$code_version" "$MINI_APP_EXAMPLE_B_VERSION" <<'PYCONFIG'
import json
import pathlib
import sys

path = pathlib.Path(sys.argv[1])
path.parent.mkdir(parents=True, exist_ok=True)
path.write_text(json.dumps(dict(zip(
    ['phase', 'version', 'codeVersion', 'exampleBVersion'], sys.argv[2:]
))))
PYCONFIG
  xcrun simctl launch --terminate-running-process \
    "$ACTIVE_SIMULATOR_ID" dev.flutter.ddm.ddmApp >/dev/null
  APP_LAUNCHED=true
  wait_for_smoke_marker \
    "MINI_APP_MVP_SMOKE_PASS run=$SMOKE_RUN_ID phase=$phase"
}

publish_example_a() {
  local version="$1"
  curl -fsS -X POST \
    "http://127.0.0.1:$SERVER_PORT/_admin/example_a/active?version=$version" \
    >/dev/null
  local metadata
  metadata="$(release_metadata)"
  grep -Fq "\"version\":\"$version\"" <<<"$metadata"
}

run_smoke_phase online-v1 "$MINI_APP_EXAMPLE_A_V1_VERSION" v1
publish_example_a "$MINI_APP_EXAMPLE_A_V2_VERSION"
run_smoke_phase online-v2 "$MINI_APP_EXAMPLE_A_V2_VERSION" v2
publish_example_a "$MINI_APP_EXAMPLE_A_V1_VERSION"
run_smoke_phase rollback-v1 "$MINI_APP_EXAMPLE_A_V1_VERSION" v1

# Stop the real server and restart the same installed host with its disk cache.
kill "$SERVER_PID"
wait "$SERVER_PID" 2>/dev/null || true
SERVER_PID=""
run_smoke_phase offline-v1 "$MINI_APP_EXAMPLE_A_V1_VERSION" v1

echo "Flutter DDM mini-app MVP validation passed."
