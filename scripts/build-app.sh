#!/bin/zsh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/dist/OnTime.app"
if [[ "$(uname -m)" != "arm64" ]]; then
    print -u2 "当前仅构建 Apple Silicon arm64 版本；Intel 版本尚未验证。"
    exit 1
fi
swift build --disable-sandbox --package-path "$ROOT" -c release
BIN="$(swift build --disable-sandbox --package-path "$ROOT" -c release --show-bin-path)"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$ROOT/.build/AppIcon.iconset"
cp "$BIN/OnTime" "$APP/Contents/MacOS/OnTime"
cp "$ROOT/scripts/Info.plist" "$APP/Contents/Info.plist"
if [[ -n "${VERSION:-}" ]]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
fi
if [[ -n "${BUILD_NUMBER:-}" ]]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$APP/Contents/Info.plist"
fi
swift "$ROOT/scripts/MakeIcon.swift" "$ROOT/.build/AppIcon.iconset"
iconutil -c icns "$ROOT/.build/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
chmod +x "$APP/Contents/MacOS/OnTime"
# Explicit opt-in only: never pick a certificate automatically from the keychain.
IDENTITY="${CODESIGN_IDENTITY:--}"
if [[ "$IDENTITY" == "-" ]]; then
    codesign --force --sign - "$APP"
else
    codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
fi
codesign --verify --strict "$APP"
print "构建完成：$APP"
