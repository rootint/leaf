#!/bin/zsh
set -eu
cd "${0:A:h}"
# Keep middle-dot separators out of the interface. Never scan notes or user data.
if LC_ALL=C grep -nF "$(printf '\302\267')" Sources/*.swift Metal/*.swift Trial/*.swift; then
    echo "Use spacing or descriptive labels instead of middle dots in UI text." >&2
    exit 1
fi
name="Leaf Metal"
metal=(Metal/*.swift)
flags=()
bundle=local.textapp.LeafMetal
if [[ "${1:-}" == "--check" ]]; then
    name="Leaf Metal Checks"
    bundle=local.textapp.LeafMetalChecks
elif [[ "${1:-}" == "--design" ]]; then
    name="Leaf Metal Design"
    bundle=local.textapp.LeafMetalDesign
    flags=(-D DESIGN)
elif [[ "${1:-}" == "--experimental" ]]; then
    name="Leaf Metal Experimental"
    bundle=local.textapp.LeafMetalExperimental
    flags=(-D DESIGN -D EXPERIMENT)
elif [[ "${1:-}" == "--check-scroll" ]]; then
    name="Leaf Scroll Checks"
    bundle=local.textapp.LeafScrollChecks
    metal=(${metal:#Metal/Check.swift} Tests/ScrollChecks.swift)
    flags=(-D DESIGN)
elif [[ "${1:-}" == "--check-features" ]]; then
    name="Leaf Feature Checks"
    bundle=local.textapp.LeafFeatureChecks
    metal=(${metal:#Metal/Check.swift} Tests/FeatureChecks.swift)
    if [[ "${2:-}" == "--design" ]]; then
        name="Leaf Design Feature Checks"
        bundle=local.textapp.LeafDesignFeatureChecks
        flags=(-D DESIGN)
    fi
fi
app="$PWD/$name.app"
cache="${TMPDIR:-/private/tmp}/LeafMetalBuild-$UID"
mkdir -p "$cache" "$app/Contents/MacOS" "$app/Contents/Resources" "Metal Notes"
export CLANG_MODULE_CACHE_PATH="$cache/modules"
sources=(Sources/*.swift)
swiftc -D METAL_EDITOR $flags -swift-version 5 -O -whole-module-optimization -target "$(uname -m)-apple-macosx14.0" -import-objc-header Sources/Markdown.h ${sources:#Sources/Check.swift} $metal -lcmark-gfm -o "$cache/LeafMetal"
cp Info.plist "$app/Contents/"
plutil -replace CFBundleIdentifier -string "$bundle" "$app/Contents/Info.plist"
for prop in CFBundleExecutable CFBundleName CFBundleDisplayName; do
    plutil -replace "$prop" -string "$name" "$app/Contents/Info.plist"
done
cp "$cache/LeafMetal" "$app/Contents/MacOS/$name.new"
mv "$app/Contents/MacOS/$name.new" "$app/Contents/MacOS/$name"
cp Metal/Leaf.metal "$app/Contents/Resources/"
if [[ ! -f "$app/Contents/Resources/Leaf.icns" ]]; then
  mkdir -p "$cache/Leaf.iconset"
  sed 's/0.52, green: 0.7, blue: 1/0.30, green: 0.86, blue: 0.75/' Icon.swift > "$cache/MetalIcon.swift"
  swift "$cache/MetalIcon.swift" "$cache/Leaf.iconset" "$app/Contents/Resources/Leaf.icns"
fi
codesign --force --sign - "$app"
