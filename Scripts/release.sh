#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out=dist/release
[[ $(uname -m) == arm64 ]] || { echo "Release builds require Apple Silicon"; exit 1; }
BUILD_DIR="$out" ./build.sh
plist="$out/AgentDust.app/Contents/Info.plist"
read_key() { plutil -extract "$1" raw -o - "$plist"; }
version=$(read_key CFBundleShortVersionString)
build=$(read_key CFBundleVersion)
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && $build =~ ^[0-9]+$ ]]
account=dev.agentdisk.mac.AgentDust
bin=(.build/artifacts/*/Sparkle/bin)
[[ ${#bin[@]} == 1 ]]
[[ $("$bin/generate_keys" --account "$account" -p) == "$(read_key SUPublicEDKey)" ]] || {
    echo "Missing or incorrect AgentDust signing key" >&2
    exit 1
}
sign() { "$bin/sign_update" --account "$account" "$@"; }
archive="AgentDust-$version.zip"
zip="$out/$archive"
cp "$out/AgentDust.zip" "$zip"
signature=$(sign -p "$zip")
sign --verify "$zip" "$signature"
feed="$out/appcast.xml"
cat > "$feed" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>AgentDust</title>
    <item>
      <title>AgentDust $version</title>
      <sparkle:version>$build</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$(read_key LSMinimumSystemVersion)</sparkle:minimumSystemVersion>
      <enclosure url="https://github.com/7inspire/AgentDust/releases/download/v$version/$archive"
                 length="$(stat -f %z "$zip")" type="application/octet-stream" sparkle:edSignature="$signature"/>
    </item>
  </channel>
</rss>
XML
sign "$feed"
sign --verify "$feed"
xmllint --noout "$feed"
shasum -a 256 "$zip" "$feed"
