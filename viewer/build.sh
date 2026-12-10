#!/bin/sh
# Build TexView.app (the texvim PDF viewer) from the Swift files here. Usage: build.sh [output-dir]
set -e
SRC="$(cd "$(dirname "$0")" && pwd)"
OUT="${1:-$HOME/.local/share/nvim-latex/texview}"
APP="$OUT/TexView.app"
mkdir -p "$APP/Contents/MacOS"
cp "$SRC/Info.plist" "$APP/Contents/Info.plist"
swiftc -O -swift-version 5 -framework Cocoa -framework PDFKit -framework CoreImage -framework CryptoKit \
  "$SRC"/*.swift -o "$APP/Contents/MacOS/texview.new"
mv -f "$APP/Contents/MacOS/texview.new" "$APP/Contents/MacOS/texview"
codesign --force --sign - "$APP" >/dev/null 2>&1 || true
# A running TexView is still the old build: quit it, the next compile / <leader>lv reopens the new one
osascript -e 'if application id "dev.texvim.viewer" is running then tell application id "dev.texvim.viewer" to quit' >/dev/null 2>&1 || true
echo "$APP"
