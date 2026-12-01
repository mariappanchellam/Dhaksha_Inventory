#!/usr/bin/env bash
# Builds the server (and the desktop version of the client) with a desktop Qt kit.
#   QT_DESKTOP=/path/to/Qt/6.x.y/gcc_64 scripts/build_server.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
: "${QT_DESKTOP:?Set QT_DESKTOP to your desktop Qt kit, e.g. ~/Qt/6.8.0/gcc_64}"
cmake -S "$ROOT" -B "$ROOT/build/desktop" -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_PREFIX_PATH="$QT_DESKTOP"
cmake --build "$ROOT/build/desktop"
echo
echo "Server : $ROOT/build/desktop/server/dhaksha_server"
echo "Client : $ROOT/build/desktop/client/dhaksha_inventory   (desktop window, handy for development)"
