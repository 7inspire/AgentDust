#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(plutil -extract CFBundleShortVersionString raw -o - Scripts/Info.plist)
notes="docs/releases/v$version.md"

# Require both localized sections before contacting GitHub.
if ! /usr/bin/perl -Mutf8 -CSD -0777 -e '
    my $body = <> // "";
    my @parts = split /^## /m, $body;
    exit 1 unless @parts == 3 && $parts[0] eq ""
        && $parts[1] =~ /\AEnglish\n.*[a-zA-Z]/s
        && $parts[2] =~ /\A简体中文\n.*\p{Han}/s;
' "$notes"; then
    echo "Expected English first, then Simplified Chinese in $notes" >&2
    exit 1
fi
case "${1:-}" in
    --check) echo "Verified $notes" ;;
    "") gh release create "v$version" "dist/release/AgentDust-$version.zip" dist/release/appcast.xml \
            --verify-tag --title "AgentDust $version" --notes-file "$notes" ;;
    *) echo "Usage: $0 [--check]" >&2; exit 2 ;;
esac
