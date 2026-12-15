#!/bin/zsh
set -eu
cd "${0:A:h}"
# Keep middle-dot separators out of the interface. Never scan notes or user data.
if LC_ALL=C grep -nF "$(printf '\302\267')" Sources/*.swift Metal/*.swift Trial/*.swift; then
    echo "Use spacing or descriptive labels instead of middle dots in UI text." >&2
    exit 1
fi
app="$PWD/${1:-Leaf}.app"
cache="${TMPDIR:-/private/tmp}/LeafBuild-$UID"
mkdir -p "$cache" "$app/Contents/MacOS" "$app/Contents/Resources"
export CLANG_MODULE_CACHE_PATH="$cache/modules"
swiftc -swift-version 5 -O -whole-module-optimization -target "$(uname -m)-apple-macosx14.0" -import-objc-header Sources/Markdown.h Sources/*.swift -lcmark-gfm -o "$cache/Leaf"
cp Info.plist "$app/Contents/"
cp "$cache/Leaf" "$app/Contents/MacOS/Leaf.new"
mv "$app/Contents/MacOS/Leaf.new" "$app/Contents/MacOS/Leaf"
if [[ ! -f "$app/Contents/Resources/Leaf.icns" || Icon.swift -nt "$app/Contents/Resources/Leaf.icns" ]]; then
  mkdir -p "$cache/Leaf.iconset"
  swift Icon.swift "$cache/Leaf.iconset" "$app/Contents/Resources/Leaf.icns"
fi
if [[ "${1:-}" == "LeafChecks" ]]; then
  plutil -replace CFBundleIdentifier -string local.textapp.LeafChecks "$app/Contents/Info.plist"
fi
codesign --force --sign - "$app"
