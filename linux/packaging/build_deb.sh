#!/bin/bash
# Builds dist/camera-shutter-count_<version>_all.deb from this checkout.
# Run from anywhere:  linux/packaging/build_deb.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LINUX="$(dirname "$HERE")"
ROOT="$(dirname "$LINUX")"
VERSION="$(tr -d '[:space:]' < "$ROOT/VERSION")"
if ! [[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "Error: VERSION must look like 1.2.3 (got '$VERSION')." >&2
    exit 1
fi

PKG="camera-shutter-count"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
LIB="$STAGE/usr/lib/$PKG"

mkdir -p "$LIB" "$STAGE/usr/bin" "$STAGE/usr/share/applications" \
         "$STAGE/usr/share/icons/hicolor/512x512/apps" "$STAGE/usr/share/doc/$PKG" "$STAGE/DEBIAN"

# Application code (no caches, no tests)
cp -R "$LINUX/csc" "$LIB/csc"
find "$LIB" -name '__pycache__' -type d -prune -exec rm -rf {} +
cp "$ROOT/VERSION" "$LIB/csc/VERSION"

cat > "$STAGE/usr/bin/$PKG" <<'LAUNCH'
#!/usr/bin/python3
import sys

sys.path.insert(0, "/usr/lib/camera-shutter-count")
from csc.ui import main  # noqa: E402

sys.exit(main())
LAUNCH
chmod 755 "$STAGE/usr/bin/$PKG"

cp "$LINUX/csc/assets/app-icon.png" "$STAGE/usr/share/icons/hicolor/512x512/apps/$PKG.png"

cat > "$STAGE/usr/share/applications/$PKG.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Camera Shutter Count
Comment=Camera shutter count and lifespan inspector
Exec=$PKG
Icon=$PKG
Terminal=false
Categories=Graphics;Photography;Utility;
StartupWMClass=com.liawboy.camerashuttercount
DESKTOP

cp "$ROOT/LICENSE" "$STAGE/usr/share/doc/$PKG/copyright"
cp "$ROOT/THIRD_PARTY_LICENSES.md" "$STAGE/usr/share/doc/$PKG/"
cp "$ROOT/CHANGELOG.md" "$STAGE/usr/share/doc/$PKG/"

INSTALLED_KB="$(du -sk "$STAGE/usr" | cut -f1)"
cat > "$STAGE/DEBIAN/control" <<CONTROL
Package: $PKG
Version: $VERSION
Section: graphics
Priority: optional
Architecture: all
Depends: python3 (>= 3.9), python3-gi, gir1.2-gtk-4.0, libimage-exiftool-perl (>= 12.38)
Recommends: python3-gphoto2
Installed-Size: $INSTALLED_KB
Maintainer: Camera Shutter Count contributors <noreply@users.noreply.github.com>
Homepage: https://github.com/liaw-boy/CameraShutterCount
Description: Camera shutter count and lifespan inspector
 Reads the shutter count from RAW/JPEG files (through exiftool) and, experimentally,
 over USB (through libgphoto2). USB access only ever sends read commands.
CONTROL

# Normalise ownership/permissions inside the package
find "$STAGE" -type d -exec chmod 755 {} +
find "$STAGE/usr/lib" "$STAGE/usr/share" -type f -exec chmod 644 {} +
chmod 755 "$STAGE/usr/bin/$PKG"

mkdir -p "$ROOT/dist"
OUT="$ROOT/dist/${PKG}_${VERSION}_all.deb"
dpkg-deb --root-owner-group --build "$STAGE" "$OUT" >/dev/null
echo "Built $OUT"
