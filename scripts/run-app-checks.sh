#!/bin/bash
# 在单独进程中链接实际应用代码。没有桌面窗口、系统墙纸写入、快捷键或 Spotlight 索引。
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
source "$ROOT/scripts/swift-sdk.sh"
opt="-Onone"
if [ "${CONFIG:-debug}" = "release" ]; then opt="-O"; fi
sources=()
while IFS= read -r -d '' path; do
    sources+=("$path")
done < <(find "$ROOT/Sources/DeskGlow" -name '*.swift' ! -name DeskGlowApp.swift -print0)
swiftc -sdk "$DESKGLOW_SDK" -target "${DESKGLOW_TEST_ARCH:-$(uname -m)}-apple-macosx13.0" \
    -whole-module-optimization "$opt" -parse-as-library -module-name DeskGlowChecks \
    "${sources[@]}" "$ROOT/ScreenSaver/DeskGlowScreenSaverView.swift" "$ROOT/scripts/app-checks/"*.swift -o "$TMP/DeskGlowChecks"
"$TMP/DeskGlowChecks"
