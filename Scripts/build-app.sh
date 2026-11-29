#!/bin/bash
set -euo pipefail

project="$(cd -- "$(dirname -- "$0")/.." && pwd -P)"
universal=false
if [ "${1:-}" = --universal ]; then
    universal=true
    shift
fi
configuration="${1:-release}"
if [ "$#" -gt 1 ] || { [ "$configuration" != debug ] && [ "$configuration" != release ]; }; then
    printf 'Usage: %s [--universal] [debug|release]\n' "$0" >&2
    exit 2
fi

build_binary() {
    local binary_directory
    swift build --package-path "$project" --configuration "$configuration" --product LauncherApp "$@" >&2 || return
    binary_directory="$(swift build --package-path "$project" --configuration "$configuration" --show-bin-path "$@")" || return
    printf '%s\n' "$binary_directory/LauncherApp"
}

output="$project/build"
mkdir -p "$output"
stage="$(mktemp -d "$output/.launcher.XXXXXX")"
trap 'rm -rf -- "$stage"' EXIT

bundle="$stage/应用台.app"
destination="$output/应用台.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
executable="$bundle/Contents/MacOS/LauncherApp"
if "$universal"; then
    minimum_macos="$(plutil -extract LSMinimumSystemVersion raw "$project/Resources/Info.plist")"
    apple_silicon="$(build_binary --triple "arm64-apple-macosx$minimum_macos")"
    intel="$(build_binary --triple "x86_64-apple-macosx$minimum_macos")"
    lipo -create "$apple_silicon" "$intel" -output "$executable"
    chmod 755 "$executable"
else
    binary="$(build_binary)"
    install -m 755 "$binary" "$executable"
fi
if [ "$configuration" = release ]; then
    xcrun strip -S "$executable"
fi
install -m 644 "$project/Resources/Info.plist" "$bundle/Contents/Info.plist"
install -m 644 "$project/Resources/LauncherIcon.icns" "$bundle/Contents/Resources/LauncherIcon.icns"
codesign --force --sign - --timestamp=none "$bundle"
codesign --verify --strict --all-architectures "$bundle"

if [ -e "$destination" ]; then
    mv "$destination" "$stage/previous.app"
fi
if ! mv "$bundle" "$destination"; then
    if [ -e "$stage/previous.app" ]; then mv "$stage/previous.app" "$destination"; fi
    exit 1
fi
printf '%s\n' "$destination"
