#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
if [ -d "/Applications/Xcode.app/Contents/Developer" ] && [ "$(xcode-select -p 2>/dev/null || true)" = "/Library/Developer/CommandLineTools" ]; then
    export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
fi
swift build --build-system native
binary_dir=$(swift build --build-system native --show-bin-path)
app_dir="$binary_dir/OWRTMac.app"
mkdir -p "$app_dir/Contents/MacOS"
mkdir -p "$app_dir/Contents/Resources"
cp "$binary_dir/OWRTMac" "$app_dir/Contents/MacOS/OWRTMac"
ditto "$binary_dir/SwiftTerm_SwiftTerm.bundle" "$app_dir/Contents/Resources/SwiftTerm_SwiftTerm.bundle"
cp Resources/Info.plist "$app_dir/Contents/Info.plist"
cp Resources/Credits.rtf "$app_dir/Contents/Resources/Credits.rtf"
cp Resources/AppIcon.icns "$app_dir/Contents/Resources/AppIcon.icns"
mkdir -p "$app_dir/Contents/Resources/ru.lproj"
cp Resources/ru.lproj/Localizable.strings "$app_dir/Contents/Resources/ru.lproj/Localizable.strings"
touch "$app_dir"
open "$app_dir"
