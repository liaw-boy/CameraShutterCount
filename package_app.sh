#!/bin/bash
# Builds the release app and packs it:
#   CameraShutterCount.app                                   (repo root, git-ignored)
#   dist/CameraShutterCount-<version>-macOS.zip              (what the update feed points to)
#   dist/CameraShutterCount-<version>-macOS.dmg              (for first installs)
# Signed ad hoc (no developer account); on another Mac the first start needs right-click > Open.
#
# Updates: the Sparkle public key lives in sparkle_public_key.txt (not secret). Without it the app is still
# built, but with update checks switched off. The private key stays in the login keychain
# (account "camera-shutter-count", made by Sparkle's generate_keys) and signs every release.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

VERSION="$(tr -d '[:space:]' < "$SCRIPT_DIR/VERSION")"
if ! [[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "Error: VERSION must look like 1.2.3 (got '$VERSION')." >&2
    exit 1
fi

FEED_URL="https://github.com/liaw-boy/CameraShutterCount/releases/latest/download/appcast.xml"
SPARKLE_PUBLIC_KEY=""
if [ -f "$SCRIPT_DIR/sparkle_public_key.txt" ]; then
    SPARKLE_PUBLIC_KEY="$(tr -d '[:space:]' < "$SCRIPT_DIR/sparkle_public_key.txt")"
    # An EdDSA public key is 32 bytes = 44 base64 characters.
    if ! [[ "$SPARKLE_PUBLIC_KEY" =~ ^[A-Za-z0-9+/]{43}=$ ]]; then
        echo "Error: sparkle_public_key.txt does not look like a Sparkle public key." >&2
        exit 1
    fi
else
    echo "Note: sparkle_public_key.txt not found: building WITHOUT update checks."
fi

echo "[1/5] Building release binary (universal: arm64 + x86_64)..."
swift build -c release --arch arm64 --arch x86_64

PRODUCTS="$SCRIPT_DIR/.build/out/Products/Release"
BIN_PATH="$PRODUCTS/CameraShutterCount"
[ -f "$BIN_PATH" ] || { echo "Error: Release binary not found at $BIN_PATH." >&2; exit 1; }
ARCHS="$(lipo -archs "$BIN_PATH")"
case "$ARCHS" in
    *arm64*x86_64*|*x86_64*arm64*) ;;
    *) echo "Error: expected a universal binary, got: $ARCHS" >&2; exit 1 ;;
esac
SPARKLE_FW="$PRODUCTS/Sparkle.framework"
[ -d "$SPARKLE_FW" ] || { echo "Error: Sparkle.framework not found in the release build." >&2; exit 1; }

APP_DIR="$SCRIPT_DIR/CameraShutterCount.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

echo "[2/5] Assembling application bundle: $APP_DIR..."
rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR" "$CONTENTS_DIR/Frameworks"

cp "$BIN_PATH" "$MACOS_DIR/CameraShutterCount"
chmod +x "$MACOS_DIR/CameraShutterCount"

# Sparkle goes to Contents/Frameworks, found through an rpath added to the executable.
ditto "$SPARKLE_FW" "$CONTENTS_DIR/Frameworks/Sparkle.framework"

# Per architecture: add the bundle rpath and drop the build machine's rpaths (folders outside the bundle where
# another program could put a fake Sparkle.framework). Only the system Swift runtime and the bundle remain.
# A universal binary is split first because the two slices carry different build-machine rpaths.
APP_BIN="$MACOS_DIR/CameraShutterCount"
THIN_DIR="$(mktemp -d)"
trap 'rm -rf "$THIN_DIR"' EXIT
for arch in $(lipo -archs "$APP_BIN"); do
    lipo -thin "$arch" "$APP_BIN" -output "$THIN_DIR/$arch"
    install_name_tool -add_rpath "@executable_path/../Frameworks" "$THIN_DIR/$arch"
    otool -l "$THIN_DIR/$arch" | awk '$1 == "cmd" { rp = ($2 == "LC_RPATH") } rp && $1 == "path" { print $2 }' |
      while IFS= read -r p; do
        case "$p" in @*|/usr/lib/swift) ;; *) install_name_tool -delete_rpath "$p" "$THIN_DIR/$arch" ;; esac
      done
done
lipo -create "$THIN_DIR"/* -output "$APP_BIN"
chmod +x "$APP_BIN"

if [ -f "$SCRIPT_DIR/Resources/AppIcon.icns" ]; then
    cp "$SCRIPT_DIR/Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
fi
cp "$SCRIPT_DIR/VERSION" "$RESOURCES_DIR/VERSION"
cp "$SCRIPT_DIR/THIRD_PARTY_LICENSES.md" "$RESOURCES_DIR/THIRD_PARTY_LICENSES.md"

echo "[3/5] Generating Info.plist..."
cat << 'EOF2' > "$CONTENTS_DIR/Info.plist"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>CameraShutterCount</string>
    <key>CFBundleIdentifier</key>
    <string>com.liawboy.camerashuttercount</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Camera Shutter Count</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIconName</key>
    <string>AppIcon</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSHumanReadableCopyright</key>
    <string>Copyright 2026. All rights reserved.</string>
    <key>NSCameraUsageDescription</key>
    <string>Access is required to read shutter actuations via USB PTP.</string>
</dict>
</plist>
EOF2

PLIST="$CONTENTS_DIR/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$PLIST"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $VERSION" "$PLIST"
if [ -n "$SPARKLE_PUBLIC_KEY" ]; then
    /usr/libexec/PlistBuddy \
        -c "Add :SUFeedURL string $FEED_URL" \
        -c "Add :SUPublicEDKey string $SPARKLE_PUBLIC_KEY" \
        -c "Add :SUEnableAutomaticChecks bool true" \
        -c "Add :SUAllowsAutomaticUpdates bool false" \
        -c "Add :SURequireSignedFeed bool true" \
        -c "Add :SUVerifyUpdateBeforeExtraction bool true" "$PLIST"
fi

echo "[4/5] Signing (ad hoc, not notarized)..."
xattr -cr "$APP_DIR"
# Sparkle (with its helper apps) first, with the hardened runtime; then the app itself.
# The app is not hardened yet: that needs a test with a real camera over USB first.
codesign --force --deep --options runtime --sign - "$CONTENTS_DIR/Frameworks/Sparkle.framework"
codesign --force --sign - "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"

echo "[5/5] Packing the zip and the disk image..."
DIST="$SCRIPT_DIR/dist"
mkdir -p "$DIST"
ZIP="$DIST/CameraShutterCount-$VERSION-macOS.zip"
DMG="$DIST/CameraShutterCount-$VERSION-macOS.dmg"
rm -f "$ZIP" "$DMG"
ditto -c -k --norsrc --noextattr --keepParent "$APP_DIR" "$ZIP"
DMG_STAGE="$DIST/.dmg-stage"
rm -rf "$DMG_STAGE"
mkdir -p "$DMG_STAGE"
ditto "$APP_DIR" "$DMG_STAGE/CameraShutterCount.app"
ln -s /Applications "$DMG_STAGE/Applications"
hdiutil create -quiet -volname "Camera Shutter Count" -srcfolder "$DMG_STAGE" -fs HFS+ -format UDZO -ov "$DMG"
rm -rf "$DMG_STAGE"
hdiutil verify -quiet "$DMG"

shasum -a 256 "$ZIP" "$DMG"
touch "$APP_DIR"
echo "Build complete: $APP_DIR"
