#!/bin/zsh
# AstroFotoHesap.swift dosyasını çift tıklanabilir bir macOS uygulamasına (.app) dönüştürür.
set -e
cd "$(dirname "$0")"

# Önce geçici klasörde derlenir; hata olursa çalışan eski sürüm yerinde kalır.
FINAL="Astro Foto Hesap.app"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
APP="$TMP/$FINAL"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos14.0" AstroFotoHesap.swift -o "$APP/Contents/MacOS/AstroFotoHesap"
cp AppIcon.icns LICENSE "$APP/Contents/Resources/"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Astro Foto Hesap</string>
    <key>CFBundleDisplayName</key><string>Astro Foto Hesap</string>
    <key>CFBundleIdentifier</key><string>com.astrofotohesap.app</string>
    <key>CFBundleExecutable</key><string>AstroFotoHesap</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP" || echo "Uyarı: imzalama başarısız oldu"

rm -rf "$FINAL"
mv "$APP" "$FINAL"
echo "Hazır: $(pwd)/$FINAL  (çalıştırmak için: open \"$FINAL\")"
