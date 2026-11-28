#!/bin/bash
# Builds dist/EazyDesc.app.
# Signs with your first code signing identity if you have one, so that macOS keeps the
# permissions you gave when you rebuild. Set SIGN_IDENTITY to choose, or "-" for ad hoc.
# Set UNIVERSAL=1 to build for Apple silicon and Intel.
set -euo pipefail
cd "$(dirname "$0")"

flags=(-c release)
[ "${UNIVERSAL:-}" = 1 ] && flags+=(--arch arm64 --arch x86_64)
[ -n "${SCRATCH:-}" ] && flags+=(--scratch-path "$SCRATCH")
swift build "${flags[@]}"
binary="$(swift build "${flags[@]}" --show-bin-path)/EazyDesc"

# Assemble and sign in a temporary folder: synced folders such as Desktop add
# file attributes that codesign rejects.
staging="$(mktemp -d)"
trap 'rm -rf "$staging"' EXIT
app="$staging/EazyDesc.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binary" "$app/Contents/MacOS/EazyDesc"
strip -S -x "$app/Contents/MacOS/EazyDesc"
cp Info.plist "$app/Contents/Info.plist"
swift make-icon.swift "$staging/EazyDesc.iconset"
iconutil -c icns -o "$app/Contents/Resources/EazyDesc.icns" "$staging/EazyDesc.iconset"

identity="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/^ *[0-9]+\)/ { print $2; exit }')}"
xattr -cr "$app"
codesign --force --options runtime --entitlements EazyDesc.entitlements --sign "${identity:--}" "$app"
codesign --verify --strict "$app"

output="${OUTPUT:-dist}"
rm -rf "$output/EazyDesc.app"
mkdir -p "$output"
ditto "$app" "$output/EazyDesc.app"
echo "Built $output/EazyDesc.app"
