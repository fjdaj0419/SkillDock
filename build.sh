#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
bash Tools/prepare.sh
mkdir -p dist
mode="${1:-release}"
swift build -c "$mode"
bin="$(swift build -c "$mode" --show-bin-path)"
app="/Applications/SkillDock.app"
rm -rf dist/SkillDock.app "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/Interface" .build/App.iconset
swift Tools/Icon.swift
iconutil -c icns .build/App.iconset -o "$app/Contents/Resources/App.icns"
cp Tools/Info.plist "$app/Contents/"
cp .deps/Yams-6.1.0/LICENSE "$app/Contents/Resources/Yams-LICENSE.txt"
cp Tools/LibYAML-LICENSE.txt "$app/Contents/Resources/"
cat .deps/Yams-6.1.0/LICENSE Tools/LibYAML-LICENSE.txt > dist/ThirdPartyNotices.txt
cp Interface/* "$app/Contents/Resources/Interface/"
cp -f "$bin/SkillDockMac" "$app/Contents/MacOS/SkillDock"
cp -f "$bin/skilldock" dist/skilldock
codesign --force --sign - "$app"
codesign --force --sign - dist/skilldock
codesign --verify --strict "$app"
