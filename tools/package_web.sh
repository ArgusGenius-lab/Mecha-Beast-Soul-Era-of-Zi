#!/usr/bin/env bash
# Export the Web build and package it as a ZIP with relative paths only,
# ready to upload to itch.io (or unzip onto GitHub Pages).
# Usage: GODOT=/path/to/godot tools/package_web.sh [output.zip]
set -euo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
OUT="${1:-steel-beast-soul-web.zip}"
rm -rf build/web && mkdir -p build/web
"$GODOT" --headless --export-release Web build/web/index.html
# PWA manifest lives at the project root; Godot does not copy it into the
# web export folder, so add it (all paths inside are relative ./...).
cp manifest.json build/web/manifest.json
touch build/web/.nojekyll
rm -f "$OUT"
(cd build/web && zip -r "../../$OUT" . -x '*.import')
echo "Wrote $OUT"
