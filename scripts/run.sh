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
cp Resources/Info.plist "$app_dir/Contents/Info.plist"
cp Resources/Credits.rtf "$app_dir/Contents/Resources/Credits.rtf"
mkdir -p "$app_dir/Contents/Resources/ru.lproj"
cp Resources/ru.lproj/Localizable.strings "$app_dir/Contents/Resources/ru.lproj/Localizable.strings"
open "$app_dir"
