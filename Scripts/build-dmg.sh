#!/bin/bash
set -euo pipefail

project="$(cd -- "$(dirname -- "$0")/.." && pwd -P)"
output="$project/build"
name=YingYongTai-macOS.dmg
mkdir -p "$output"
stage="$(mktemp -d "$output/.disk-image.XXXXXX")"
trap 'rm -rf -- "$stage"' EXIT

bundle="$("$project/Scripts/build-app.sh" --universal)"
contents="$stage/contents"
mkdir "$contents"
ditto "$bundle" "$contents/应用台.app"
ln -s /Applications "$contents/Applications"
lipo "$contents/应用台.app/Contents/MacOS/LauncherApp" -verify_arch arm64 x86_64
codesign --verify --strict --all-architectures "$contents/应用台.app"

hdiutil create -quiet -volname '应用台' -srcfolder "$contents" -fs HFS+ -format UDZO "$stage/$name"
hdiutil verify "$stage/$name" >/dev/null
mv -f "$stage/$name" "$output/$name"
printf '%s\n' "$output/$name"
