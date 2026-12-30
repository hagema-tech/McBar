#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="McBar"
VERSION="1.0.3"
DIST_DIR="$ROOT_DIR/dist"
ZIP_PATH="$DIST_DIR/$APP_NAME-$VERSION.zip"

"$ROOT_DIR/Scripts/build.sh"

mkdir -p "$DIST_DIR"
rm -f "$ZIP_PATH"

ditto -c -k --sequesterRsrc --keepParent "$ROOT_DIR/build/$APP_NAME.app" "$ZIP_PATH"
SHA256=$(shasum -a 256 "$ZIP_PATH" | awk '{print $1}')

echo ""
echo "Release archive : $ZIP_PATH"
echo "SHA256          : $SHA256"
echo ""
echo "Upload $ZIP_PATH to GitHub Releases (tag v$VERSION) and update Casks/mcbar.rb with the SHA256 above."
