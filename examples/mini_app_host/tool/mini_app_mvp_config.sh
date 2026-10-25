#!/usr/bin/env bash

# Development-only signing material. Module metadata lives in package pubspecs.
BUILD_DIR="$APP_ROOT/build/mini_apps/debug"
: "${MINI_APP_DEV_SIGNING_KEY:=local-ddm-mvp-signing-key}"
export MINI_APP_DEV_SIGNING_KEY

load_demo_versions() {
  read -r MINI_APP_HELLO_V1_VERSION MINI_APP_HELLO_V2_VERSION < <(
    "$DART" run "$SCRIPT_DIR/read_demo_versions.dart" \
      "$BUILD_DIR/build.json"
  )
  [[ -n "$MINI_APP_HELLO_V1_VERSION" && -n "$MINI_APP_HELLO_V2_VERSION" ]] || {
    echo "error: hello smoke fixtures are missing from build.json" >&2
    exit 1
  }
  export MINI_APP_HELLO_V1_VERSION MINI_APP_HELLO_V2_VERSION
}
