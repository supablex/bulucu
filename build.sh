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

# Sabit "designated requirement": izinler (Masaüstü erişimi vb.) cdhash'e değil
# bundle id'ye bağlanır, böylece yeniden derlemelerde kaybolmaz.
codesign --force --sign - --identifier com.gurayyilmaz.bulucu \
    -r='designated => identifier "com.gurayyilmaz.bulucu"' "$APP" 2>/dev/null || true

echo "==> Bitti: $PWD/$APP"
echo "    Kurmak için:   ./build.sh install   (/Applications/Bulucu.app)"
echo "    ya da $APP'ı /Applications klasörüne sürükle."
echo "    Çalıştırmak için: open \"$APP\""

if [ "${1:-}" = "install" ]; then
    rm -rf /Applications/Bulucu.app
    cp -R "$APP" /Applications/
    echo "==> Kuruldu: /Applications/Bulucu.app"
fi
