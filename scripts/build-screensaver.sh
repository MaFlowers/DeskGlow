#!/bin/bash
# 生成宿主可加载的 .saver 插件，在编译、链接或签名失败时保留上次构建。
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/scripts/swift-sdk.sh"
source "$ROOT/scripts/bundle-tools.sh"
mkdir -p "$ROOT/dist"
OUT="$ROOT/dist/DeskGlow.saver"
TMP="$(mktemp -d "$ROOT/dist/.saver.XXXXXXXX")"
trap 'rm -rf "$TMP"' EXIT
BUNDLE="$TMP/DeskGlow.saver"
mkdir -p "$BUNDLE/Contents/MacOS"
BINARIES=()
for cpu in "${DESKGLOW_ARCHS[@]}"; do
    TARGET="$cpu-apple-macosx13.0"
    echo "==> 编译原生屏保 $TARGET"
    swiftc -sdk "$DESKGLOW_SDK" -target "$TARGET" -module-name DeskGlowScreenSaver \
        -O -whole-module-optimization -parse-as-library -emit-object \
        "$ROOT/Sources/DeskGlow/Models/MediaTypes.swift" \
        "$ROOT/Sources/DeskGlow/Services/ImageLoader.swift" \
        "$ROOT/ScreenSaver/DeskGlowScreenSaverView.swift" -o "$TMP/$cpu.o"
    swiftc -sdk "$DESKGLOW_SDK" -target "$TARGET" -Xlinker -bundle \
        "$TMP/$cpu.o" -o "$TMP/saver-$cpu"
    BINARIES+=("$TMP/saver-$cpu")
done
deskglow_merge_binaries "$BUNDLE/Contents/MacOS/DeskGlowScreenSaver" "${BINARIES[@]}"
cp "$ROOT/ScreenSaver/Info.plist" "$BUNDLE/Contents/Info.plist"
printf 'BNDL????' > "$BUNDLE/Contents/PkgInfo"
deskglow_sign_bundle "$BUNDLE"
deskglow_publish_bundle "$BUNDLE" "$OUT"
echo "构建完成：$OUT"
