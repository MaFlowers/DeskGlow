#!/bin/bash
# 逻辑自检：使用临时目录验证模型、存储与真实文件读写。
# 无需 XCTest（Command Line Tools 环境即可运行）。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

source "$ROOT/scripts/swift-sdk.sh"

swiftc -sdk "$DESKGLOW_SDK" -target "${DESKGLOW_TEST_ARCH:-$(uname -m)}-apple-macosx13.0" \
    -o "$TMP/logic-checks" \
    "$ROOT/Sources/DeskGlow/Models/MediaTypes.swift" \
    "$ROOT/Sources/DeskGlow/Models/Models.swift" \
    "$ROOT/Sources/DeskGlow/Models/PersistedState.swift" \
    "$ROOT/Sources/DeskGlow/Models/WallpaperAdjustment.swift" \
    "$ROOT/Sources/DeskGlow/Models/WallpaperRules.swift" \
    "$ROOT/Sources/DeskGlow/Models/LibraryHealth.swift" \
    "$ROOT/Sources/DeskGlow/Models/ColorFamily.swift" \
    "$ROOT/Sources/DeskGlow/Models/KeyboardNavigationPolicy.swift" \
    "$ROOT/Sources/DeskGlow/Models/CacheMaintenancePolicy.swift" \
    "$ROOT/Sources/DeskGlow/Models/LoginScreenWallpaperGuide.swift" \
    "$ROOT/Sources/DeskGlow/Engine/VideoLoopTransitionPlan.swift" \
    "$ROOT/Sources/DeskGlow/Engine/HDRPolicy.swift" \
    "$ROOT/Sources/DeskGlow/Models/AppWallpaperRule.swift" \
    "$ROOT/Sources/DeskGlow/Services/HotKeyBinding.swift" \
    "$ROOT/Sources/DeskGlow/Services/WallpaperLibrary.swift" \
    "$ROOT/scripts/logic-checks/LibraryChecks.swift" \
    "$ROOT/Sources/DeskGlow/Services/ImageLoader.swift" \
    "$ROOT/Sources/DeskGlow/Services/StateStore.swift" \
    "$ROOT/Sources/DeskGlow/Support/L10n.swift" \
    "$ROOT/Sources/DeskGlow/Support/Log.swift" \
    "$ROOT/scripts/logic-checks/main.swift"

"$TMP/logic-checks"
