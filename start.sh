#!/usr/bin/env bash
set -euo pipefail

cd "$(/usr/bin/dirname "$0")"
PROJECT_DIR="$(/usr/bin/pwd -P)"
PORT="${PORT:-3000}"
DIST_DIR="$PROJECT_DIR/dist"

mkdir -p "$DIST_DIR"
if [[ -f package.json ]]; then
  /usr/bin/time -p npm install --no-audit --no-fund
  if npm run --silent build >/dev/null 2>&1; then
    :
  fi
fi

# The project is a static single-file app; copy the source and local Three.js module.
/usr/bin/time -p cp -f "$PROJECT_DIR/index.html" "$DIST_DIR/index.html"
/usr/bin/time -p cp -f "$PROJECT_DIR/three.module.js" "$DIST_DIR/three.module.js"

if [[ -n "${OPENCODE_WEB_DIR:-}" ]]; then
  /usr/bin/time -p mkdir -p "$OPENCODE_WEB_DIR"
  /usr/bin/time -p /usr/bin/python3 - "$OPENCODE_WEB_DIR/deployment-output.json" "$PROJECT_DIR" "$DIST_DIR" <<'PY'
import json, sys
with open(sys.argv[1], 'w', encoding='utf-8') as f:
    json.dump({'project': sys.argv[2], 'directory': sys.argv[3]}, f)
PY
fi

exec /usr/bin/time -p python3 -m http.server "$PORT" --bind 0.0.0.0 --directory "$DIST_DIR"
