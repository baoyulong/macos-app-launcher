#!/bin/bash
set -euo pipefail

project="$(cd -- "$(dirname -- "$0")/.." && pwd -P)"
scratch="$(mktemp -d -t launcher-layout)"
trap 'rm -rf -- "$scratch"' EXIT

swiftc "$project"/Sources/LauncherCore/*.swift "$project/Tests/LayoutChecks.swift" -o "$scratch/check-layout"
"$scratch/check-layout"
