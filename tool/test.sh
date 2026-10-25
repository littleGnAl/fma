#!/usr/bin/env bash
set -euo pipefail

WORKSPACE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." >/dev/null 2>&1 && pwd)"
DART="${FLUTTER_ROOT:-$WORKSPACE_ROOT/flutter}/bin/cache/dart-sdk/bin/dart"
export PUB_HOSTED_URL="${PUB_HOSTED_URL:-https://pub.flutter-io.cn}"
cd "$WORKSPACE_ROOT"
"$DART" pub get
(
  cd "$WORKSPACE_ROOT/examples/ddm_experiments"
  "$DART" pub get
)
"$DART" analyze pkgs
"$DART" analyze examples
for package in "$WORKSPACE_ROOT"/pkgs/*; do
  [[ -d "$package/test" ]] || continue
  (
    cd "$package"
    if grep -Eq '^  (flutter|flutter_test):' pubspec.yaml; then
      "$WORKSPACE_ROOT/tool/use_ios_ddm.sh" flutter test --no-pub
    else
      "$DART" test
    fi
  )
done
