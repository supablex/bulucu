#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

echo "==> Derleniyor (release, $(uname -m))..."
swift build -c release

BIN=".build/release/Bulucu"
APP="Bulucu.app"

echo "==> Paketleniyor: $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Bulucu"
cp "Resources/Info.plist" "$APP/Contents/Info.plist"
if [ -f "Resources/AppIcon.icns" ]; then
    cp "Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi

codesign --force --sign - "$APP" 2>/dev/null || true

echo "==> Bitti: $PWD/$APP"
echo "    Kurmak için:   ./build.sh install   (/Applications/Bulucu.app)"
echo "    ya da $APP'ı /Applications klasörüne sürükle."
echo "    Çalıştırmak için: open \"$APP\""

if [ "${1:-}" = "install" ]; then
    rm -rf /Applications/Bulucu.app
    cp -R "$APP" /Applications/
    echo "==> Kuruldu: /Applications/Bulucu.app"
fi
