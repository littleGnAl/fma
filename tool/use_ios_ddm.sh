#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
WORKSPACE_ROOT="$(cd "$SCRIPT_DIR/.." >/dev/null 2>&1 && pwd)"
source "$SCRIPT_DIR/src/toolchain.sh"

usage() {
  cat <<'EOF'
Usage:
  ./tool/use_ios_ddm.sh apply
  ./tool/use_ios_ddm.sh apply-release
  ./tool/use_ios_ddm.sh restore
  ./tool/use_ios_ddm.sh restore-release
  ./tool/use_ios_ddm.sh status
  ./tool/use_ios_ddm.sh is-release-ddm
  ./tool/use_ios_ddm.sh flutter <flutter arguments...>

Commands:
  apply    Download the normal iOS cache for the pinned revision, back it up,
           and replace the Debug iOS engine with the DDM artifact.
  apply-release
           Back up and replace the iOS Release engine with the DDM artifact.
  restore  Restore the normal Debug iOS engine cache.
  restore-release
           Restore the normal iOS Release engine cache.
  status   Show the active cache and architectures in Flutter.xcframework.
  is-release-ddm
           Exit successfully only when the pinned Release DDM engine is active.
  flutter  Run this checkout's Flutter tool with the pinned engine revision.

Environment overrides:
  FLUTTER_ROOT             Flutter source directory (default: ./flutter). A
                           custom root must be a Git checkout at the pinned
                           Flutter revision.
  DDM_ARCHIVE              DDM artifact path (default: ./ios-ddm-artifacts.zip)
  DDM_RELEASE_ARCHIVE      Release DDM artifact path
                           (default: ./ios-release-ddm-artifacts.zip)
  FLUTTER_STORAGE_BASE_URL Artifact mirror (default: https://storage.googleapis.com)
  PUB_HOSTED_URL            Pub package mirror (default: https://pub.flutter-io.cn)

Examples:
  ./tool/use_ios_ddm.sh apply
  ./tool/use_ios_ddm.sh apply-release
  ./tool/use_ios_ddm.sh flutter devices
  ./tool/use_ios_ddm.sh flutter run --debug -d <simulator-id>
  ./tool/use_ios_ddm.sh restore
EOF
}

verify_release_inputs() {
  verify_common_inputs
  [[ -f "$DDM_RELEASE_ARCHIVE" ]] || \
    fail "Release DDM artifact not found: $DDM_RELEASE_ARCHIVE"

  local actual_sha256
  actual_sha256="$(shasum -a 256 "$DDM_RELEASE_ARCHIVE" | awk '{print $1}')"
  [[ "$actual_sha256" == "$DDM_RELEASE_SHA256" ]] || \
    fail "Release DDM artifact checksum mismatch: expected $DDM_RELEASE_SHA256, got $actual_sha256"
}

show_status() {
  local simulator_binary="$IOS_CACHE/$DDM_SIMULATOR_BINARY"
  local device_binary="$IOS_CACHE/Flutter.xcframework/ios-arm64/Flutter.framework/Flutter"
  local simulator_sha256=""
  local release_device_binary="$IOS_RELEASE_CACHE/Flutter.xcframework/ios-arm64/Flutter.framework/Flutter"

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

  if release_ddm_is_active; then
    echo "Active iOS Release engine: DDM ($FLUTTER_REVISION)"
  elif [[ -f "$DDM_RELEASE_MARKER" ]]; then
    echo "Active iOS Release engine: marker is stale or binary does not match DDM"
  elif [[ -d "$IOS_RELEASE_CACHE" ]]; then
    echo "Active iOS Release engine: standard or unknown"
  else
    echo "Active iOS Release engine: cache is missing"
  fi

  if [[ -f "$release_device_binary" ]]; then
    echo "Release device architectures: $(lipo -archs "$release_device_binary")"
  fi
  if [[ -d "$IOS_RELEASE_CACHE_BACKUP" ]]; then
    echo "Standard Release cache backup: $IOS_RELEASE_CACHE_BACKUP"
  fi
}

release_ddm_is_active() {
  local release_device_binary="$IOS_RELEASE_CACHE/Flutter.xcframework/ios-arm64/Flutter.framework/Flutter"
  [[ -f "$DDM_RELEASE_MARKER" ]] && \
    [[ "$(<"$DDM_RELEASE_MARKER")" == "$FLUTTER_REVISION" ]] && \
    [[ -f "$release_device_binary" ]] && \
    [[ "$(shasum -a 256 "$release_device_binary" | awk '{print $1}')" == \
      "$DDM_RELEASE_DEVICE_BINARY_SHA256" ]]
}

apply_ddm() {
  verify_debug_inputs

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

apply_release_ddm() {
  verify_release_inputs

  if release_ddm_is_active; then
    echo "DDM iOS Release engine is already installed."
    show_status
    return
  fi

  echo "Preparing Flutter Release cache for $FLUTTER_REVISION..."
  FLUTTER_PREBUILT_ENGINE_VERSION="$FLUTTER_REVISION" \
    FLUTTER_STORAGE_BASE_URL="$FLUTTER_STORAGE_BASE_URL" \
    PUB_HOSTED_URL="$PUB_HOSTED_URL" \
    "$FLUTTER_BIN" precache --ios
  verify_cached_toolchain

  [[ ! -d "$IOS_RELEASE_CACHE_BACKUP" ]] || \
    fail "Release backup already exists but the active cache is not a valid DDM artifact"
  [[ -d "$IOS_RELEASE_CACHE" ]] || \
    fail "normal iOS Release cache was not created: $IOS_RELEASE_CACHE"
  [[ -f "$IOS_RELEASE_CACHE/LICENSE" ]] || \
    fail "normal iOS Release cache does not contain LICENSE"

  local extract_dir
  extract_dir="$(mktemp -d "${TMPDIR:-/tmp}/flutter-ios-release-ddm.XXXXXX")"
  trap '
    rm -rf "$extract_dir"
    if [[ ! -d "$IOS_RELEASE_CACHE" ]] && [[ -d "$IOS_RELEASE_CACHE_BACKUP" ]]; then
      mv "$IOS_RELEASE_CACHE_BACKUP" "$IOS_RELEASE_CACHE"
    fi
  ' EXIT

  ditto -x -k "$DDM_RELEASE_ARCHIVE" "$extract_dir"
  [[ -f "$extract_dir/Flutter.xcframework/Info.plist" ]] || \
    fail "Release DDM archive does not contain Flutter.xcframework"
  [[ -f "$extract_dir/gen_snapshot_arm64" ]] || \
    fail "Release DDM archive does not contain gen_snapshot_arm64"
  cp "$IOS_RELEASE_CACHE/LICENSE" "$extract_dir/LICENSE"

  mv "$IOS_RELEASE_CACHE" "$IOS_RELEASE_CACHE_BACKUP"
  mv "$extract_dir" "$IOS_RELEASE_CACHE"
  trap - EXIT

  chmod +x "$IOS_RELEASE_CACHE/gen_snapshot_arm64"
  printf '%s\n' "$FLUTTER_REVISION" >"$DDM_RELEASE_MARKER"

  echo "DDM iOS Release engine installed."
  show_status
}

restore_standard_cache() {
  local cache="$1"
  local backup="$2"
  local marker="$3"
  local build_mode="$4"

  [[ -d "$backup" ]] || fail "standard iOS $build_mode cache backup not found: $backup"

  if [[ -d "$cache" ]]; then
    [[ -f "$marker" ]] || \
      fail "current iOS $build_mode cache is not marked as DDM; refusing to remove it"
    rm -rf "$cache"
  fi

  mv "$backup" "$cache"
  echo "Standard iOS $build_mode engine restored."
  show_status
}

restore_standard() {
  restore_standard_cache "$IOS_CACHE" "$IOS_CACHE_BACKUP" "$DDM_MARKER" Debug
}

restore_standard_release() {
  restore_standard_cache \
    "$IOS_RELEASE_CACHE" \
    "$IOS_RELEASE_CACHE_BACKUP" \
    "$DDM_RELEASE_MARKER" \
    Release
}

run_flutter() {
  verify_common_inputs
  verify_cached_toolchain
  shift
  FLUTTER_PREBUILT_ENGINE_VERSION="$FLUTTER_REVISION" \
    FLUTTER_STORAGE_BASE_URL="$FLUTTER_STORAGE_BASE_URL" \
    PUB_HOSTED_URL="$PUB_HOSTED_URL" \
    exec "$FLUTTER_BIN" "$@"
}

command="${1:-}"
case "$command" in
  apply|apply-release|restore|restore-release|status|is-release-ddm)
    [[ "$(uname -s)" == Darwin ]] || fail "iOS engine management requires macOS"
    ;;
esac

case "$command" in
  apply)
    apply_ddm
    ;;
  apply-release)
    apply_release_ddm
    ;;
  restore)
    restore_standard
    ;;
  restore-release)
    restore_standard_release
    ;;
  status)
    show_status
    ;;
  is-release-ddm)
    release_ddm_is_active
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
