#!/bin/zsh
# AIMonitor'ü derleyip build/AIMonitor.app paketini oluşturur.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
APP=build/AIMonitor.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/AIMonitor "$APP/Contents/MacOS/"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>AI Monitor</string>
    <key>CFBundleIdentifier</key><string>com.kaanhoca.aimonitor</string>
    <key>CFBundleExecutable</key><string>AIMonitor</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$APP"
echo "Hazır: $APP"
