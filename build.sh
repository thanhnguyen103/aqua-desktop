#!/bin/sh
set -e
cd "$(dirname "$0")"
app="build/Aqua Desktop.app/Contents"
mkdir -p "$app/MacOS"
swiftc -O Sources/*.swift -o "$app/MacOS/AquaDesktop"
cat > "$app/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>AquaDesktop</string>
<key>CFBundleIdentifier</key><string>local.aqua-desktop</string>
<key>CFBundleName</key><string>Aqua Desktop</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
P
codesign --force -s - "build/Aqua Desktop.app"
