#!/bin/bash
set -euo pipefail

project="$(cd -- "$(dirname -- "$0")/.." && pwd -P)"
configuration=release
if [ "$#" -gt 0 ]; then configuration="$1"; fi
case "$configuration" in
    debug|release) ;;
    *) printf 'Usage: %s [debug|release]\n' "$0" >&2; exit 2 ;;
esac

swift build --package-path "$project" --configuration "$configuration" --product LauncherApp
binary_directory="$(swift build --package-path "$project" --configuration "$configuration" --show-bin-path)"

output="$project/build"
mkdir -p "$output"
stage="$(mktemp -d "$output/.launcher.XXXXXX")"
trap 'rm -rf -- "$stage"' EXIT

bundle="$stage/应用台.app"
destination="$output/应用台.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
install -m 755 "$binary_directory/LauncherApp" "$bundle/Contents/MacOS/LauncherApp"
install -m 644 "$project/Resources/Info.plist" "$bundle/Contents/Info.plist"
install -m 644 "$project/Resources/LauncherIcon.icns" "$bundle/Contents/Resources/LauncherIcon.icns"
codesign --force --sign - --timestamp=none "$bundle"
codesign --verify --strict "$bundle"

if [ -e "$destination" ]; then
    mv "$destination" "$stage/previous.app"
fi
if ! mv "$bundle" "$destination"; then
    if [ -e "$stage/previous.app" ]; then mv "$stage/previous.app" "$destination"; fi
    exit 1
fi
printf '%s\n' "$destination"
