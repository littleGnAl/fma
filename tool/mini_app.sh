#!/usr/bin/env bash
set -euo pipefail

WORKSPACE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." >/dev/null 2>&1 && pwd)"
export FLUTTER_ROOT="${FLUTTER_ROOT:-$WORKSPACE_ROOT/flutter}"
DART="$FLUTTER_ROOT/bin/cache/dart-sdk/bin/dart"
exec "$DART" run "$WORKSPACE_ROOT/pkgs/mini_app_tool/bin/mini_app_tool.dart" "$@"
