#!/usr/bin/env bash
# Builds the Debian/Ubuntu installer build/dhaksha-inventory_<version>_amd64.deb.
# Run package_linux.sh first (it collects the server, Qt libraries and web site).
#   scripts/package_deb.sh [version]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${1:-1.0.0}"
SRC="$ROOT/build/package-linux/DhakshaInventory"
[ -x "$SRC/dhaksha_server" ] || { echo "Run scripts/package_linux.sh first."; exit 1; }
PKG="$ROOT/build/deb/dhaksha-inventory_${VERSION}_amd64"
D="$ROOT/packaging/deb"
rm -rf "$ROOT/build/deb" && mkdir -p "$PKG/DEBIAN" "$PKG/opt/dhaksha-inventory" "$PKG/usr/bin" \
    "$PKG/lib/systemd/system" "$PKG/etc/default" "$PKG/usr/share/applications" \
    "$PKG/usr/share/icons/hicolor/scalable/apps" "$PKG/usr/share/doc/dhaksha-inventory"

cp -r "$SRC/dhaksha_server" "$SRC/lib" "$SRC/plugins" "$SRC/qt.conf" "$SRC/web" "$PKG/opt/dhaksha-inventory/"
install -m 755 "$D/dhaksha-inventory" "$PKG/usr/bin/dhaksha-inventory"
install -m 644 "$D/dhaksha-inventory.service" "$PKG/lib/systemd/system/"
install -m 644 "$D/default" "$PKG/etc/default/dhaksha-inventory"
install -m 644 "$D/dhaksha-inventory.desktop" "$PKG/usr/share/applications/"
install -m 644 "$D/dhaksha-inventory.svg" "$PKG/usr/share/icons/hicolor/scalable/apps/"
install -m 644 "$ROOT/README.md" "$ROOT/docs/PUBLIC_KEY_AUTH.md" "$ROOT/third_party/monocypher/LICENCE.md" "$PKG/usr/share/doc/dhaksha-inventory/"
install -m 755 "$D/postinst" "$D/prerm" "$D/postrm" "$PKG/DEBIAN/"
echo "/etc/default/dhaksha-inventory" > "$PKG/DEBIAN/conffiles"
find "$PKG/opt" -type d -exec chmod 755 {} \; ; find "$PKG/opt" -type f -exec chmod 644 {} \; ; chmod 755 "$PKG/opt/dhaksha-inventory/dhaksha_server"

cat > "$PKG/DEBIAN/control" <<CTRL
Package: dhaksha-inventory
Version: $VERSION
Section: misc
Priority: optional
Architecture: amd64
Maintainer: Dhaksha Inventory <noreply@example.invalid>
Installed-Size: $(du -sk "$PKG" | cut -f1)
Depends: libc6 (>= 2.34), libstdc++6, adduser, libgl1, libegl1, libopengl0, libx11-6, libxkbcommon0, libfontconfig1, libfreetype6, libpng16-16t64 | libpng16-16, libdbus-1-3, libgssapi-krb5-2, zlib1g, libglib2.0-0t64 | libglib2.0-0, libssl3t64 | libssl3
Recommends: xdg-utils
Description: Dhaksha Inventory - spare part request server
 Web based inventory request system written in Qt/C++ and QML. Installs the
 server as a system service together with the web site it publishes.
 Customers and the inventory officer use it from any web browser.
CTRL
dpkg-deb --build --root-owner-group "$PKG" "$ROOT/build/dhaksha-inventory_${VERSION}_amd64.deb" >/dev/null
echo "Created $ROOT/build/dhaksha-inventory_${VERSION}_amd64.deb"
