#!/bin/zsh
# Bygger Perfish.app i ./build. Kör med --install för att kopiera till /Applications.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release

APP=build/Perfish.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/Perfish" "$APP/Contents/MacOS/Perfish"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Perfish</string>
    <key>CFBundleDisplayName</key><string>Perfish</string>
    <key>CFBundleIdentifier</key><string>se.local.perfish</string>
    <key>CFBundleExecutable</key><string>Perfish</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP"
echo "Klar: $APP"

if [[ "${1:-}" == "--install" ]]; then
    pkill -x Perfish 2>/dev/null || true
    rm -rf /Applications/Perfish.app
    cp -R "$APP" /Applications/
    open /Applications/Perfish.app
    echo "Installerad i /Applications"
fi
