#!/usr/bin/env bash
# Builds the QML client for the browser (Qt for WebAssembly) and collects the
# files the server has to publish into build/web.
#   source /path/to/emsdk/emsdk_env.sh
#   QT_WASM=/path/to/Qt/6.x.y/wasm_singlethread QT_DESKTOP=/path/to/Qt/6.x.y/gcc_64 scripts/build_web.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
: "${QT_WASM:?Set QT_WASM to the Qt WebAssembly kit, e.g. ~/Qt/6.8.0/wasm_singlethread}"
: "${QT_DESKTOP:?Set QT_DESKTOP to the matching desktop Qt kit, e.g. ~/Qt/6.8.0/gcc_64}"
"$QT_WASM/bin/qt-cmake" -S "$ROOT" -B "$ROOT/build/wasm" -G Ninja -DCMAKE_BUILD_TYPE=Release -DQT_HOST_PATH="$QT_DESKTOP"
cmake --build "$ROOT/build/wasm"

WEB="$ROOT/build/web"
rm -rf "$WEB" && mkdir -p "$WEB"
cp "$ROOT/client/web/index.html" "$WEB/"
cp "$ROOT/build/wasm/client/dhaksha_inventory.js" "$ROOT/build/wasm/client/dhaksha_inventory.wasm" \
   "$ROOT/build/wasm/client/qtloader.js" "$WEB/"
# Pre-compress: the server sends the .gz version to browsers (about 4x smaller download).
gzip -9 -k "$WEB/dhaksha_inventory.wasm" "$WEB/dhaksha_inventory.js"
echo
echo "Web site files are in $WEB"
echo "Start the server with:  dhaksha_server --web-root $WEB"
