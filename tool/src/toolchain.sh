# Sourced by setup.sh and use_ios_ddm.sh after they locate WORKSPACE_ROOT.
# Keep the pins in sync with pkgs/mini_app_tool/lib/src/toolchain.dart.
FLUTTER_REVISION="ca65e673b81f382debd360b837c0359597995119"
DART_REVISION="c3c8164fe3982662b1118c56911e739644bcdcfe"
DDM_SHA256="75abd295f894f2d88e8eae745b7c1b7a9592f3ff5f6c1bd080ffa2c872db763c"
DDM_SIMULATOR_BINARY="Flutter.xcframework/ios-arm64_x86_64-simulator/Flutter.framework/Flutter"
DDM_SIMULATOR_BINARY_SHA256="6bd16b1552b921ca73b7bb9e65b459ca3d17691b5eb00142c01661ca93f27d92"
DDM_RELEASE_SHA256="6441c7492d37ca62617cb8a869ac93b22101a1156531ee7ee23375de062887f9"
DDM_RELEASE_DEVICE_BINARY_SHA256="75b6c922cc5d0df9cb331d5bd65b02eb1bb3532972d138f4b6f2d7827d282dcf"
DEFAULT_STORAGE_BASE_URL="https://storage.googleapis.com"
DEFAULT_PUB_HOSTED_URL="https://pub.flutter-io.cn"

DEFAULT_FLUTTER_ROOT="$WORKSPACE_ROOT/flutter"
FLUTTER_ROOT="${FLUTTER_ROOT:-$DEFAULT_FLUTTER_ROOT}"
DDM_ARCHIVE="${DDM_ARCHIVE:-$WORKSPACE_ROOT/ios-ddm-artifacts.zip}"
DDM_RELEASE_ARCHIVE="${DDM_RELEASE_ARCHIVE:-$WORKSPACE_ROOT/ios-release-ddm-artifacts.zip}"
FLUTTER_STORAGE_BASE_URL="${FLUTTER_STORAGE_BASE_URL:-$DEFAULT_STORAGE_BASE_URL}"
PUB_HOSTED_URL="${PUB_HOSTED_URL:-$DEFAULT_PUB_HOSTED_URL}"
REVISION_FILE="$WORKSPACE_ROOT/.flutter-source-revision"
FLUTTER_BIN="$FLUTTER_ROOT/bin/flutter"
IOS_CACHE="$FLUTTER_ROOT/bin/cache/artifacts/engine/ios"
IOS_CACHE_BACKUP="$FLUTTER_ROOT/bin/cache/artifacts/engine/ios.standard"
DDM_MARKER="$IOS_CACHE/.ddm-revision"
IOS_RELEASE_CACHE="$FLUTTER_ROOT/bin/cache/artifacts/engine/ios-release"
IOS_RELEASE_CACHE_BACKUP="$FLUTTER_ROOT/bin/cache/artifacts/engine/ios-release.standard"
DDM_RELEASE_MARKER="$IOS_RELEASE_CACHE/.ddm-revision"

fail() {
  echo "error: $*" >&2
  exit 1
}

verify_common_inputs() {
  [[ -x "$FLUTTER_BIN" ]] || fail "Flutter executable not found: $FLUTTER_BIN"
  if [[ "$FLUTTER_ROOT" == "$DEFAULT_FLUTTER_ROOT" && ! -e "$FLUTTER_ROOT/.git" ]]; then
    [[ -f "$REVISION_FILE" ]] || fail "revision marker not found: $REVISION_FILE"
    [[ "$(<"$REVISION_FILE")" == "$FLUTTER_REVISION" ]] || \
      fail "Flutter source revision marker does not match $FLUTTER_REVISION"
  else
    local flutter_git_revision
    flutter_git_revision="$(git -C "$FLUTTER_ROOT" rev-parse HEAD 2>/dev/null)" || \
      fail "FLUTTER_ROOT must be a Git checkout at $FLUTTER_REVISION"
    [[ "$flutter_git_revision" == "$FLUTTER_REVISION" ]] || \
      fail "FLUTTER_ROOT is at $flutter_git_revision, expected $FLUTTER_REVISION"
  fi
  [[ -f "$FLUTTER_ROOT/DEPS" ]] || fail "Flutter DEPS file not found: $FLUTTER_ROOT/DEPS"
  grep -Fq "'dart_revision': '$DART_REVISION'" "$FLUTTER_ROOT/DEPS" || \
    fail "Flutter source does not pin Dart revision $DART_REVISION"
}

verify_debug_archive() {
  [[ -f "$1" ]] || fail "DDM artifact not found: $1"
  local actual_sha256
  actual_sha256="$(shasum -a 256 "$1" | awk '{print $1}')"
  [[ "$actual_sha256" == "$DDM_SHA256" ]] || \
    fail "DDM artifact checksum mismatch: expected $DDM_SHA256, got $actual_sha256"
}

verify_debug_inputs() {
  verify_common_inputs
  verify_debug_archive "$DDM_ARCHIVE"
}

verify_cached_toolchain() {
  local engine_stamp="$FLUTTER_ROOT/bin/cache/engine.stamp"
  local dart_revision_file="$FLUTTER_ROOT/bin/cache/dart-sdk/revision"

  [[ -f "$engine_stamp" ]] || fail "Flutter engine stamp not found: $engine_stamp"
  [[ "$(<"$engine_stamp")" == "$FLUTTER_REVISION" ]] || \
    fail "cached Engine revision does not match $FLUTTER_REVISION"
  [[ -f "$dart_revision_file" ]] || \
    fail "Dart SDK revision file not found: $dart_revision_file"
  [[ "$(<"$dart_revision_file")" == "$DART_REVISION" ]] || \
    fail "cached Dart SDK revision does not match $DART_REVISION"
}
