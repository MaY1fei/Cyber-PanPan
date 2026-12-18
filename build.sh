#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
shasum -a 256 -c SHA256SUMS
mkdir -p build.noindex
dest=$(mktemp -d build.noindex/1.39.5.XXXXXX)
app="$dest/赛博盘盘.app"
ditto -x -k Cyber-PanPan-1.39.5.zip "$dest"
test "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" = 1.39.5
xcrun swiftc -O -target arm64-apple-macosx13.0 main.swift -o "$app/Contents/MacOS/Rock"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
echo "$app"
