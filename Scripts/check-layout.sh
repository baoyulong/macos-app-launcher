#!/bin/bash
set -euo pipefail

project="$(cd -- "$(dirname -- "$0")/.." && pwd -P)"
scratch="$(mktemp -d -t launcher-layout)"
trap 'rm -rf -- "$scratch"' EXIT

swiftc -emit-library -static -emit-module -module-name LauncherCore \
    -emit-module-path "$scratch/LauncherCore.swiftmodule" \
    "$project"/Sources/LauncherCore/*.swift -o "$scratch/libLauncherCore.a"
swiftc -I "$scratch" "$project/Sources/LauncherApp/CanvasMetrics.swift" \
    "$project/Tests/LayoutChecks.swift" "$scratch/libLauncherCore.a" -o "$scratch/check-layout"
"$scratch/check-layout"
