#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKSPACE_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
source "$SCRIPT_DIR/src/toolchain.sh"
export FLUTTER_ROOT FLUTTER_STORAGE_BASE_URL PUB_HOSTED_URL
export FLUTTER_PREBUILT_ENGINE_VERSION="$FLUTTER_REVISION"

platform="$(uname -s)"
[[ "$platform" == Darwin || "$platform" == Linux ]] || fail "Use macOS or Linux for setup."
scratch="$(mktemp -d "$WORKSPACE_ROOT/.fma-setup.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT

# Never switch branches or reset a developer's existing Flutter checkout.
if [[ "$FLUTTER_ROOT" == "$DEFAULT_FLUTTER_ROOT" && ! -e "$FLUTTER_ROOT" ]]; then
  git init -q "$scratch/flutter"
  git -C "$scratch/flutter" remote add origin https://github.com/flutter/flutter.git
  git -C "$scratch/flutter" fetch --depth=1 origin "$FLUTTER_REVISION"
  git -C "$scratch/flutter" checkout -q --detach "$FLUTTER_REVISION"
  mv "$scratch/flutter" "$FLUTTER_ROOT"
fi
verify_common_inputs

if [[ ! -e "$DDM_ARCHIVE" && "$DDM_ARCHIVE" == "$WORKSPACE_ROOT/ios-ddm-artifacts.zip" ]]; then
  curl -fSL --retry 3 -o "$scratch/ios.zip" \
    "$FLUTTER_STORAGE_BASE_URL/flutter_infra_release/flutter/$FLUTTER_REVISION/ios-ddm/artifacts.zip"
  verify_debug_archive "$scratch/ios.zip"
  mv "$scratch/ios.zip" "$DDM_ARCHIVE"
fi

if [[ "$platform" == Darwin ]]; then
  "$SCRIPT_DIR/use_ios_ddm.sh" apply
else
  verify_debug_archive "$DDM_ARCHIVE"
  "$FLUTTER_BIN" --no-version-check precache --universal
  verify_cached_toolchain
  # The compiler tests hash this binary for runtimeId. Linux never runs it.
  unzip -qn "$DDM_ARCHIVE" "$DDM_SIMULATOR_BINARY" -d "$IOS_CACHE"
  actual="$(shasum -a 256 "$IOS_CACHE/$DDM_SIMULATOR_BINARY" | awk '{print $1}')"
  [[ "$actual" == "$DDM_SIMULATOR_BINARY_SHA256" ]] || \
    fail "Unexpected simulator binary in $IOS_CACHE. Use a dedicated Flutter checkout."
fi

cd "$WORKSPACE_ROOT"
"$FLUTTER_ROOT/bin/cache/dart-sdk/bin/dart" pub get
