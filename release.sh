#!/bin/bash
# Makes the update feed for the current VERSION and, with --publish, the GitHub release (macOS + Linux files).
#   ./package_app.sh && ./release.sh        -> dist/appcast.xml (signed) for the macOS zip. Publishes nothing.
#   ./release.sh --publish                  -> rebuilds from HEAD, creates tag v<version> and the GitHub release
#
# --publish refuses unless: the working tree is clean, you are on main, HEAD is pushed, the tag and release do not
# exist yet, CHANGELOG.md has a dated section for this version, and the Linux package for this version is in dist/.
# Signing uses the EdDSA private key in the login keychain (account "camera-shutter-count"); without it no
# update can be published. The installed app reads .../releases/latest/download/appcast.xml, so every release
# must carry appcast.xml.
set -euo pipefail

PUBLISH=0
case "${1:-}" in
  "") ;;
  --publish) PUBLISH=1 ;;
  *) echo "usage: $0 [--publish]" >&2; exit 2 ;;
esac

cd "$(dirname "$0")"
ROOT="$(pwd)"
VERSION="$(tr -d '[:space:]' < VERSION)"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "bad VERSION: $VERSION" >&2; exit 1; }
REPO="liaw-boy/CameraShutterCount"
TAG="v$VERSION"
ZIP="$ROOT/dist/CameraShutterCount-$VERSION-macOS.zip"
DMG="$ROOT/dist/CameraShutterCount-$VERSION-macOS.dmg"
DEB="$ROOT/dist/camera-shutter-count_${VERSION}_all.deb"      # built on Linux: linux/packaging/build_deb.sh

if [ "$PUBLISH" = 1 ]; then
  [ -z "$(git status --porcelain)" ] || { echo "working tree not clean" >&2; exit 1; }
  [ "$(git rev-parse --abbrev-ref HEAD)" = main ] || { echo "not on main" >&2; exit 1; }
  # origin must be exactly github.com/$REPO, since every git step below uses it.
  origin_url="$(git remote get-url origin | tr '[:upper:]' '[:lower:]')"
  origin_url="${origin_url%/}"; origin_url="${origin_url%.git}"
  printf '%s\n' "$origin_url" | grep -Eqx \
    "(https://([^/@#?[:space:]]+@)?github\.com/|git@github\.com:|ssh://git@github\.com(:[0-9]+)?/)$(echo "$REPO" | tr '[:upper:]' '[:lower:]')" \
    || { echo "origin is not github.com/$REPO" >&2; exit 1; }
  git fetch -q origin main
  [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || { echo "HEAD is not the pushed origin/main" >&2; exit 1; }
  if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then echo "tag $TAG exists" >&2; exit 1; fi
  rc=0; git ls-remote --exit-code --tags origin "refs/tags/$TAG" >/dev/null || rc=$?
  case "$rc" in
    2) ;;
    0) echo "tag $TAG exists on GitHub" >&2; exit 1 ;;
    *) echo "could not check GitHub for tag $TAG (git ls-remote exit $rc)" >&2; exit 1 ;;
  esac
  releases="$(gh release list --repo "$REPO" --limit 1000 --json tagName --jq '.[].tagName')" \
    || { echo "could not list GitHub releases (is gh logged in?)" >&2; exit 1; }
  if printf '%s\n' "$releases" | grep -qxF "$TAG"; then
    echo "release $TAG already exists on GitHub (maybe a draft from a failed run): delete it first" >&2; exit 1
  fi
  grep -qE "^## $VERSION — [0-9]{4}-[0-9]{2}-[0-9]{2}" CHANGELOG.md \
    || { echo "CHANGELOG.md needs a dated heading: '## $VERSION — YYYY-MM-DD' (not '尚未發佈')" >&2; exit 1; }
  [ -f sparkle_public_key.txt ] || { echo "missing sparkle_public_key.txt: this release could never update itself" >&2; exit 1; }
  [ -f "$DEB" ] || { echo "missing $DEB: build it on Linux (linux/packaging/build_deb.sh) and copy it to dist/" >&2; exit 1; }
  ./package_app.sh      # clean build of exactly this commit
fi

[ -f "$ZIP" ] || { echo "missing $ZIP (run ./package_app.sh first)" >&2; exit 1; }
TOOLS=".build/artifacts/sparkle/Sparkle/bin"
[ -x "$TOOLS/generate_appcast" ] || { echo "missing Sparkle tools (run swift package resolve)" >&2; exit 1; }

STAGE=".build/appcast"
rm -rf "$STAGE"; mkdir -p "$STAGE"
cp "$ZIP" "$STAGE/"
# This version's section of CHANGELOG.md: the notes in the update dialog and on the GitHub release.
NOTES_DIR=".build/release-notes"
rm -rf "$NOTES_DIR"; mkdir -p "$NOTES_DIR"
awk -v v="$VERSION" '
  index($0, "## " v " ") == 1 { on = 1; next }
  on && /^## / { exit }
  on { print }
' CHANGELOG.md > "$NOTES_DIR/section.md"
[ -s "$NOTES_DIR/section.md" ] || { echo "no CHANGELOG.md section for $VERSION" >&2; exit 1; }
{ echo "<pre style=\"white-space: pre-wrap; font: 13px -apple-system\">"
  sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' "$NOTES_DIR/section.md"
  echo "</pre>"; } > "$STAGE/CameraShutterCount-$VERSION-macOS.html"

"$TOOLS/generate_appcast" --account camera-shutter-count \
  --download-url-prefix "https://github.com/$REPO/releases/download/$TAG/" \
  --embed-release-notes "$STAGE"
cp "$STAGE/appcast.xml" "$ROOT/dist/appcast.xml"
echo "appcast: $ROOT/dist/appcast.xml"

if [ "$PUBLISH" = 1 ]; then
  cp "$NOTES_DIR/section.md" "$NOTES_DIR/release.md"
  cat >> "$NOTES_DIR/release.md" <<'NOTES'

**macOS 13+:** open the `.dmg` and drag the app to Applications. It is ad-hoc signed and not notarized, so the first start needs right-click → Open. Later versions: the app's 檢查更新 installs them.
**Linux (Debian / Ubuntu):** `sudo apt install ./camera-shutter-count_<version>_all.deb` (installs exiftool too). The app shows a notice when a newer release exists.
Reading photo files needs exiftool 12.38 or newer.
NOTES
  # The release creates the tag at this commit in the same step, so a failed upload leaves no stray tag.
  gh release create "$TAG" "$ZIP" "$DMG" "$DEB" "$ROOT/dist/appcast.xml" --repo "$REPO" \
    --title "Camera Shutter Count $VERSION" --target "$(git rev-parse HEAD)" \
    --notes-file "$NOTES_DIR/release.md" --latest
  echo "published: https://github.com/$REPO/releases/tag/$TAG"
  git fetch -q origin "refs/tags/$TAG:refs/tags/$TAG" \
    || echo "warning: release is published, but fetching tag $TAG failed; run git fetch --tags later" >&2
fi
