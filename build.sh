#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export CLANG_MODULE_CACHE_PATH="$PWD/.build/clang" SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/modules"
out="${BUILD_DIR:-dist}"
app="$out/AgentDust.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" .build/AgentDust.iconset
swift build --disable-sandbox -c release
cp .build/release/AgentDust "$app/Contents/MacOS/"
mkdir -p "$app/Contents/Frameworks"
ditto .build/release/Sparkle.framework "$app/Contents/Frameworks/Sparkle.framework"
cp Scripts/Sparkle-LICENSE.txt "$app/Contents/Resources/"
cp Scripts/Info.plist "$app/Contents/"
icon="$app/Contents/Resources/AgentDust.icns"
if [[ ! -f "$icon" || Scripts/Icon.swift -nt "$icon" || Scripts/AgentDust.png -nt "$icon" ]]; then
    swift Scripts/Icon.swift .build/AgentDust.iconset
    iconutil -c icns .build/AgentDust.iconset -o "$icon"
fi
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
touch "$app"
ditto -c -k --keepParent "$app" "$out/AgentDust.zip"
echo "$PWD/$app"
