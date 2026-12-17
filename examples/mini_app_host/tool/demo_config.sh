#!/usr/bin/env bash

# Development-only signing material. Module metadata lives in package pubspecs.
BUILD_DIR="$APP_ROOT/build/mini_apps/debug"
: "${MINI_APP_DEV_SIGNING_KEY:=local-ddm-demo-signing-key}"
export MINI_APP_DEV_SIGNING_KEY

load_demo_versions() {
  read -r MINI_APP_EXAMPLE_A_V1_VERSION MINI_APP_EXAMPLE_A_V2_VERSION MINI_APP_EXAMPLE_B_VERSION < <(
    "$DART" run "$SCRIPT_DIR/read_demo_versions.dart" \
      "$BUILD_DIR/build.json"
  )
  [[ -n "$MINI_APP_EXAMPLE_A_V1_VERSION" && -n "$MINI_APP_EXAMPLE_A_V2_VERSION" && \
      -n "$MINI_APP_EXAMPLE_B_VERSION" ]] || {
    echo "error: example_a and example_b demo packages are missing from build.json" >&2
    exit 1
  }
  export MINI_APP_EXAMPLE_A_V1_VERSION MINI_APP_EXAMPLE_A_V2_VERSION MINI_APP_EXAMPLE_B_VERSION
}
