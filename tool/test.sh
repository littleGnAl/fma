#!/usr/bin/env bash
set -euo pipefail

WORKSPACE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export FLUTTER_ROOT="${FLUTTER_ROOT:-$WORKSPACE_ROOT/flutter}"
export PUB_HOSTED_URL="${PUB_HOSTED_URL:-https://pub.flutter-io.cn}"
DART="$FLUTTER_ROOT/bin/cache/dart-sdk/bin/dart"
cd "$WORKSPACE_ROOT"
if [[ ! -x "$DART" ]]; then
  echo 'Run ./tool/setup.sh to prepare the pinned Flutter SDK first.' >&2
  exit 1
fi

for script in tool/*.sh tool/src/*.sh examples/mini_app_host/tool/*.sh; do
  bash -n "$script"
done
"$DART" pub get
"$DART" format --output=none --set-exit-if-changed pkgs examples
"$DART" analyze --fatal-infos pkgs
"$DART" analyze --fatal-infos examples
for package in "$WORKSPACE_ROOT"/pkgs/*; do
  [[ -d "$package/test" ]] || continue
  (
    cd "$package"
    if grep -Eq '^  (flutter|flutter_test):' pubspec.yaml; then
      "$WORKSPACE_ROOT/tool/use_ios_ddm.sh" flutter --no-version-check test --no-pub
    else
      "$DART" test
    fi
  )
done
