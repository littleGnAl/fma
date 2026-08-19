#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
FLUTTER_REVISION="ca65e673b81f382debd360b837c0359597995119"
DART_REVISION="c3c8164fe3982662b1118c56911e739644bcdcfe"
DDM_SHA256="75abd295f894f2d88e8eae745b7c1b7a9592f3ff5f6c1bd080ffa2c872db763c"
DDM_SIMULATOR_BINARY_SHA256="6bd16b1552b921ca73b7bb9e65b459ca3d17691b5eb00142c01661ca93f27d92"
DEFAULT_STORAGE_BASE_URL="https://storage.flutter-io.cn"
DEFAULT_PUB_HOSTED_URL="https://pub.flutter-io.cn"

DEFAULT_FLUTTER_ROOT="$SCRIPT_DIR/flutter"
FLUTTER_ROOT="${FLUTTER_ROOT:-$DEFAULT_FLUTTER_ROOT}"
DDM_ARCHIVE="${DDM_ARCHIVE:-$SCRIPT_DIR/ios-ddm-artifacts.zip}"
FLUTTER_STORAGE_BASE_URL="${FLUTTER_STORAGE_BASE_URL:-$DEFAULT_STORAGE_BASE_URL}"
PUB_HOSTED_URL="${PUB_HOSTED_URL:-$DEFAULT_PUB_HOSTED_URL}"
REVISION_FILE="$SCRIPT_DIR/.flutter-source-revision"
FLUTTER_BIN="$FLUTTER_ROOT/bin/flutter"
IOS_CACHE="$FLUTTER_ROOT/bin/cache/artifacts/engine/ios"
IOS_CACHE_BACKUP="$FLUTTER_ROOT/bin/cache/artifacts/engine/ios.standard"
DDM_MARKER="$IOS_CACHE/.ddm-revision"

usage() {
  cat <<'EOF'
Usage:
  ./use_ios_ddm.sh apply
  ./use_ios_ddm.sh restore
  ./use_ios_ddm.sh status
  ./use_ios_ddm.sh flutter <flutter arguments...>

Commands:
  apply    Download the normal iOS cache for the pinned revision, back it up,
           and replace the Debug iOS engine with the DDM artifact.
  restore  Restore the normal Debug iOS engine cache.
  status   Show the active cache and architectures in Flutter.xcframework.
  flutter  Run this checkout's Flutter tool with the pinned engine revision.

Environment overrides:
  FLUTTER_ROOT             Flutter source directory (default: ./flutter). A
                           custom root must be a Git checkout at the pinned
                           Flutter revision.
  DDM_ARCHIVE              DDM artifact path (default: ./ios-ddm-artifacts.zip)
  FLUTTER_STORAGE_BASE_URL Artifact mirror (default: https://storage.flutter-io.cn)
  PUB_HOSTED_URL            Pub package mirror (default: https://pub.flutter-io.cn)

Examples:
  ./use_ios_ddm.sh apply
  ./use_ios_ddm.sh flutter devices
  ./use_ios_ddm.sh flutter run --debug -d <simulator-id>
  ./use_ios_ddm.sh restore
EOF
}

fail() {
  echo "error: $*" >&2
  exit 1
}

verify_inputs() {
  [[ "$(uname -s)" == "Darwin" ]] || fail "iOS DDM validation requires macOS"
  [[ -x "$FLUTTER_BIN" ]] || fail "Flutter executable not found: $FLUTTER_BIN"
  if [[ "$FLUTTER_ROOT" == "$DEFAULT_FLUTTER_ROOT" ]]; then
    [[ -f "$REVISION_FILE" ]] || fail "revision marker not found: $REVISION_FILE"
    [[ "$(<"$REVISION_FILE")" == "$FLUTTER_REVISION" ]] || \
      fail "Flutter source revision marker does not match $FLUTTER_REVISION"
  else
    local flutter_git_revision
    flutter_git_revision="$(git -C "$FLUTTER_ROOT" rev-parse HEAD 2>/dev/null)" || \
      fail "custom FLUTTER_ROOT must be a Git checkout at $FLUTTER_REVISION"
    [[ "$flutter_git_revision" == "$FLUTTER_REVISION" ]] || \
      fail "custom FLUTTER_ROOT is at $flutter_git_revision, expected $FLUTTER_REVISION"
  fi
  [[ -f "$FLUTTER_ROOT/DEPS" ]] || fail "Flutter DEPS file not found: $FLUTTER_ROOT/DEPS"
  grep -Fq "'dart_revision': '$DART_REVISION'" "$FLUTTER_ROOT/DEPS" || \
    fail "Flutter source does not pin Dart revision $DART_REVISION"
  [[ -f "$DDM_ARCHIVE" ]] || fail "DDM artifact not found: $DDM_ARCHIVE"

  local actual_sha256
  actual_sha256="$(shasum -a 256 "$DDM_ARCHIVE" | awk '{print $1}')"
  [[ "$actual_sha256" == "$DDM_SHA256" ]] || \
    fail "DDM artifact checksum mismatch: expected $DDM_SHA256, got $actual_sha256"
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

show_status() {
  local simulator_binary="$IOS_CACHE/Flutter.xcframework/ios-arm64_x86_64-simulator/Flutter.framework/Flutter"
  local device_binary="$IOS_CACHE/Flutter.xcframework/ios-arm64/Flutter.framework/Flutter"
  local simulator_sha256=""

  if [[ -f "$simulator_binary" ]]; then
    simulator_sha256="$(shasum -a 256 "$simulator_binary" | awk '{print $1}')"
  fi

  if [[ -f "$DDM_MARKER" ]] && \
      [[ "$(<"$DDM_MARKER")" == "$FLUTTER_REVISION" ]] && \
      [[ "$simulator_sha256" == "$DDM_SIMULATOR_BINARY_SHA256" ]]; then
    echo "Active iOS Debug engine: DDM ($FLUTTER_REVISION)"
  elif [[ -f "$DDM_MARKER" ]]; then
    echo "Active iOS Debug engine: marker is stale or binary does not match DDM"
  elif [[ -d "$IOS_CACHE" ]]; then
    echo "Active iOS Debug engine: standard or unknown"
  else
    echo "Active iOS Debug engine: cache is missing"
  fi

  if [[ -f "$simulator_binary" ]]; then
    echo "Simulator architectures: $(lipo -archs "$simulator_binary")"
  fi
  if [[ -f "$device_binary" ]]; then
    echo "Device architectures: $(lipo -archs "$device_binary")"
  fi
  if [[ -d "$IOS_CACHE_BACKUP" ]]; then
    echo "Standard cache backup: $IOS_CACHE_BACKUP"
  fi
}

apply_ddm() {
  verify_inputs

  echo "Preparing Flutter cache for $FLUTTER_REVISION..."
  FLUTTER_PREBUILT_ENGINE_VERSION="$FLUTTER_REVISION" \
    FLUTTER_STORAGE_BASE_URL="$FLUTTER_STORAGE_BASE_URL" \
    PUB_HOSTED_URL="$PUB_HOSTED_URL" \
    "$FLUTTER_BIN" precache --ios
  verify_cached_toolchain

  if [[ ! -d "$IOS_CACHE_BACKUP" ]]; then
    [[ -d "$IOS_CACHE" ]] || fail "normal iOS cache was not created: $IOS_CACHE"
    mv "$IOS_CACHE" "$IOS_CACHE_BACKUP"
  elif [[ -d "$IOS_CACHE" ]] && [[ ! -f "$DDM_MARKER" ]]; then
    fail "backup already exists but current iOS cache is not marked as DDM; refusing to overwrite it"
  fi

  local extract_dir
  extract_dir="$(mktemp -d "${TMPDIR:-/tmp}/flutter-ios-ddm.XXXXXX")"
  trap 'rm -rf "$extract_dir"' EXIT

  ditto -x -k "$DDM_ARCHIVE" "$extract_dir"
  [[ -f "$extract_dir/Flutter.xcframework/Info.plist" ]] || \
    fail "DDM archive does not contain Flutter.xcframework"
  [[ -f "$extract_dir/gen_snapshot_arm64" ]] || \
    fail "DDM archive does not contain gen_snapshot_arm64"
  [[ -f "$IOS_CACHE_BACKUP/LICENSE" ]] || \
    fail "normal iOS cache backup does not contain LICENSE"

  # EngineCachedArtifact considers the iOS cache incomplete without LICENSE.
  # The DDM archive omits it, so preserve the matching standard artifact copy
  # to prevent the next Flutter command from downloading over the DDM engine.
  cp "$IOS_CACHE_BACKUP/LICENSE" "$extract_dir/LICENSE"

  if [[ -d "$IOS_CACHE" ]]; then
    rm -rf "$IOS_CACHE"
  fi
  mv "$extract_dir" "$IOS_CACHE"
  trap - EXIT

  chmod +x "$IOS_CACHE/gen_snapshot_arm64"
  printf '%s\n' "$FLUTTER_REVISION" >"$DDM_MARKER"

  echo "DDM iOS Debug engine installed."
  show_status
}

restore_standard() {
  [[ -d "$IOS_CACHE_BACKUP" ]] || fail "standard iOS cache backup not found: $IOS_CACHE_BACKUP"

  if [[ -d "$IOS_CACHE" ]]; then
    [[ -f "$DDM_MARKER" ]] || \
      fail "current iOS cache is not marked as DDM; refusing to remove it"
    rm -rf "$IOS_CACHE"
  fi

  mv "$IOS_CACHE_BACKUP" "$IOS_CACHE"
  echo "Standard iOS Debug engine restored."
  show_status
}

run_flutter() {
  verify_inputs
  verify_cached_toolchain
  shift
  FLUTTER_PREBUILT_ENGINE_VERSION="$FLUTTER_REVISION" \
    FLUTTER_STORAGE_BASE_URL="$FLUTTER_STORAGE_BASE_URL" \
    PUB_HOSTED_URL="$PUB_HOSTED_URL" \
    exec "$FLUTTER_BIN" "$@"
}

command="${1:-}"
case "$command" in
  apply)
    apply_ddm
    ;;
  restore)
    restore_standard
    ;;
  status)
    show_status
    ;;
  flutter)
    run_flutter "$@"
    ;;
  -h|--help|help|'')
    usage
    ;;
  *)
    usage >&2
    fail "unknown command: $command"
    ;;
esac
