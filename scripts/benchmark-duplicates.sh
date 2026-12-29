#!/bin/bash
# 单独计时疑似重复分组。比较其他版本时传入该版本的项目目录。
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SOURCE_ROOT="$(cd "${1:-$ROOT}" && pwd)"
SOURCES="$SOURCE_ROOT/Sources/DeskGlow"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
source "$ROOT/scripts/swift-sdk.sh"

swiftc -O -whole-module-optimization -sdk "$DESKGLOW_SDK" \
    "$SOURCES"/Models/*.swift \
    "$SOURCES"/Engine/{VideoLoopTransitionPlan,HDRPolicy}.swift \
    "$SOURCES/Services/HotKeyBinding.swift" "$SOURCES/Support/L10n.swift" \
    "$ROOT/scripts/benchmark-duplicates/main.swift" -o "$TMP/benchmark"
/usr/bin/time -l "$TMP/benchmark" "${2:-1800}"
