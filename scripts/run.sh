#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
swift build --build-system native
binary_dir=$(swift build --build-system native --show-bin-path)
app_dir="$binary_dir/OWRTMac.app"
mkdir -p "$app_dir/Contents/MacOS"
mkdir -p "$app_dir/Contents/Resources"
cp "$binary_dir/OWRTMac" "$app_dir/Contents/MacOS/OWRTMac"
ditto "$binary_dir/SwiftTerm_SwiftTerm.bundle" "$app_dir/Contents/Resources/SwiftTerm_SwiftTerm.bundle"
cp Resources/AppIcon.icns "$app_dir/Contents/Resources/AppIcon.icns"
cat > "$app_dir/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>OWRTMac</string>
    <key>CFBundleIdentifier</key><string>com.owrtmac.app</string>
    <key>CFBundleName</key><string>OWRTMac</string>
    <key>CFBundleIconFile</key><string>AppIcon.icns</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
touch "$app_dir"
open "$app_dir"
