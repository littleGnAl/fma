#!/usr/bin/env bash
set -euo pipefail

WORKSPACE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." >/dev/null 2>&1 && pwd)"
DART="${FLUTTER_ROOT:-$WORKSPACE_ROOT/flutter}/bin/cache/dart-sdk/bin/dart"
cd "$WORKSPACE_ROOT"
exec "$DART" run mini_app_tool "$@"
