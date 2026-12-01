#!/usr/bin/env bash
# Collects the Linux server, the Qt libraries it needs and the web site into
# build/DhakshaInventory-linux-x64.tar.gz. Run build_server.sh and build_web.sh first.
#   QT_DESKTOP=/path/to/Qt/6.x.y/gcc_64 scripts/package_linux.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
: "${QT_DESKTOP:?Set QT_DESKTOP to your desktop Qt kit, e.g. ~/Qt/6.11.1/gcc_64}"
SERVER="${SERVER_BIN:-$ROOT/build/desktop/server/dhaksha_server}"
WEB="${WEB_DIR:-$ROOT/build/web}"
OUT="$ROOT/build/package-linux/DhakshaInventory"
rm -rf "$ROOT/build/package-linux" && mkdir -p "$OUT/lib" "$OUT/plugins/sqldrivers" "$OUT/plugins/tls" "$OUT/plugins/imageformats"

cp "$SERVER" "$OUT/dhaksha_server"
cp -r "$WEB" "$OUT/web"
# Qt libraries (and the ICU libraries shipped with Qt) the server is linked against
LD_LIBRARY_PATH="$QT_DESKTOP/lib" ldd "$SERVER" | awk '{print $3}' | grep -F "$QT_DESKTOP/lib" | xargs -I{} cp -L {} "$OUT/lib/"
cp -L "$QT_DESKTOP/plugins/sqldrivers/libqsqlite.so" "$OUT/plugins/sqldrivers/"
cp -L "$QT_DESKTOP"/plugins/tls/*.so "$OUT/plugins/tls/"
cp -L "$QT_DESKTOP"/plugins/imageformats/libqjpeg.so "$OUT/plugins/imageformats/"
printf '[Paths]\nPrefix = .\nPlugins = plugins\n' > "$OUT/qt.conf"
cat > "$OUT/start_server.sh" <<'EOS'
#!/usr/bin/env bash
# Starts the Dhaksha Inventory server, then open http://localhost:8080
DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$DIR"
export LD_LIBRARY_PATH="$DIR/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
exec ./dhaksha_server --web-root web --port 8080 --database dhaksha_inventory.db "$@"
EOS
chmod +x "$OUT/start_server.sh" "$OUT/dhaksha_server"
cat > "$OUT/README_LINUX.txt" <<'EOS'
Dhaksha Inventory - Linux package (x86-64)

  ./start_server.sh            then open http://localhost:8080

The first start prints an "officer setup code" for creating the inventory
officer account. dhaksha_inventory.db (created on first start) holds all data.

If the server does not start on a minimal system, install the graphics
libraries Qt links against:   sudo apt install libgl1 libegl1 libxkbcommon0 libfontconfig1
EOS
tar -C "$ROOT/build/package-linux" -czf "$ROOT/build/DhakshaInventory-linux-x64.tar.gz" DhakshaInventory
echo "Created $ROOT/build/DhakshaInventory-linux-x64.tar.gz"
