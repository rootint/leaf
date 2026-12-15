#!/bin/zsh
set -eu
cd "${0:A:h}"
# Keep middle-dot separators out of the interface. Never scan notes or user data.
if LC_ALL=C grep -nF "$(printf '\302\267')" Sources/*.swift Metal/*.swift Trial/*.swift; then
    echo "Use spacing or descriptive labels instead of middle dots in UI text." >&2
    exit 1
fi
name="Leaf Trial"
bundle=local.textapp.LeafTrial
if [[ "${1:-}" == "--check" ]]; then
    name="Leaf Trial Checks"
    bundle=local.textapp.LeafTrialChecks
fi
app="$PWD/$name.app"
cache="${TMPDIR:-/private/tmp}/LeafMetalBuild-$UID"
mkdir -p "$cache" "$app/Contents/MacOS" "$app/Contents/Resources" "Trial Notes"
export CLANG_MODULE_CACHE_PATH="$cache/modules"
sources=(Sources/*.swift)
metal=(Metal/*.swift)
swiftc -D BLIND -D METAL_EDITOR -swift-version 5 -O -whole-module-optimization -target "$(uname -m)-apple-macosx14.0" -import-objc-header Sources/Markdown.h ${sources:#Sources/Check.swift} ${metal:#Metal/Check.swift} Trial/*.swift -lcmark-gfm -o "$cache/LeafMetal"
cp Info.plist "$app/Contents/"
plutil -replace CFBundleIdentifier -string "$bundle" "$app/Contents/Info.plist"
for prop in CFBundleExecutable CFBundleName CFBundleDisplayName; do
    plutil -replace "$prop" -string "$name" "$app/Contents/Info.plist"
done
cp "$cache/LeafMetal" "$app/Contents/MacOS/$name.new"
mv "$app/Contents/MacOS/$name.new" "$app/Contents/MacOS/$name"
if [[ ! -f Trial/.order ]]; then
  python3 -c 'import secrets,pathlib; a=[0,1,2]; secrets.SystemRandom().shuffle(a); pathlib.Path("Trial/.order").write_bytes(bytes(a))'
fi
cp Trial/.order "$app/Contents/Resources/Trial.dat"
cp Metal/Leaf.metal "$app/Contents/Resources/"
if [[ ! -f "$app/Contents/Resources/Leaf.icns" ]]; then
  mkdir -p "$cache/Leaf.iconset"
  sed 's/0.52, green: 0.7, blue: 1/0.78, green: 0.60, blue: 0.99/' Icon.swift > "$cache/MetalIcon.swift"
  swift "$cache/MetalIcon.swift" "$cache/Leaf.iconset" "$app/Contents/Resources/Leaf.icns"
fi
codesign --force --sign - "$app"
