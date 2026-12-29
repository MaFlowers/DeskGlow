#!/bin/bash
# 构建 DeskGlow.app（需要 macOS 13+ 与 Xcode 或 Command Line Tools 中的 Swift 5.9+）
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="DeskGlow"
BUILD_DIR="$ROOT/build"
OUTPUT="$BUILD_DIR/$APP_NAME.app"
CONFIG="${CONFIG:-release}"

cd "$ROOT"

# 在 IDE 等受限沙盒中运行时，SwiftPM 无法再启动嵌套沙盒（sandbox_apply: Operation not permitted），
# 此时自动改用 --disable-sandbox 重试；也可以显式设置 SWIFTPM_DISABLE_SANDBOX=1
swift_build() {
    local output rc
    if [ "${SWIFTPM_DISABLE_SANDBOX:-0}" = "1" ]; then
        swift build --disable-sandbox "${SDK_ARGS[@]}" "$@"
        return $?
    fi
    set +e
    output="$(swift build "${SDK_ARGS[@]}" "$@" 2>&1)"
    rc=$?
    set -e
    if [ $rc -eq 0 ]; then
        [ -n "$output" ] && printf '%s\n' "$output"
        return 0
    fi
    if printf '%s\n' "$output" | grep -q "sandbox_apply: Operation not permitted"; then
        echo "提示：当前环境不允许 SwiftPM 启动嵌套沙盒，改用 --disable-sandbox 重试" >&2
        swift build --disable-sandbox "${SDK_ARGS[@]}" "$@"
        return $?
    fi
    printf '%s\n' "$output" >&2
    return $rc
}

source "$ROOT/scripts/swift-sdk.sh"
source "$ROOT/scripts/bundle-tools.sh"
SDK_ARGS=(--sdk "$DESKGLOW_SDK")

# 提取 AppIntents / AppShortcuts 常量元数据（用于生成 Metadata.appintents，让快捷指令 App 无需 Xcode 即可发现动作）
mkdir -p "$BUILD_DIR"
CONST_TMP="$(mktemp -d "$BUILD_DIR/.package.XXXXXXXX")"
APP_DIR="$CONST_TMP/$APP_NAME.app"
trap 'rm -rf "$CONST_TMP"' EXIT
cat > "$CONST_TMP/protocols.json" <<'EOF'
["AppIntent", "AppShortcutsProvider"]
EOF
case "$CONFIG" in
    debug|release) ;;
    *) echo "CONFIG 应为 debug 或 release" >&2; exit 1 ;;
esac

BINARIES=()
for cpu in "${DESKGLOW_ARCHS[@]}"; do
    echo "==> 编译 Swift 包（${CONFIG} · ${cpu}）"
    options=(-c "$CONFIG")
    if [ "$cpu" != "$(uname -m)" ]; then
        # 隔离交叉编译产物，避免新的 SwiftPM 构建系统为两个架构复用同一路径。
        options+=(--triple "$cpu-apple-macosx13.0" --scratch-path "$ROOT/.build/cross-$cpu")
    fi
    swift_build "${options[@]}"
    path="$(swift_build "${options[@]}" --show-bin-path)/$APP_NAME"
    if [ ! -x "$path" ]; then
        echo "错误：没有找到可执行文件 $path" >&2
        exit 1
    fi
    lipo -verify_arch "$cpu" "$path"
    BINARIES+=("$path")
done

echo "==> 组装 $APP_NAME.app"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
BIN_PATH="$APP_DIR/Contents/MacOS/$APP_NAME"
deskglow_merge_binaries "$BIN_PATH" "${BINARIES[@]}"
if [ "$CONFIG" = release ]; then
    # 本地保留可符号化崩溃日志的 dSYM，安装包中只带运行所需的符号。
    dsymutil "$BIN_PATH" -o "$CONST_TMP/$APP_NAME.app.dSYM"
    if codesign --display "$BIN_PATH" >/dev/null 2>&1; then
        codesign --remove-signature "$BIN_PATH"
    fi
    strip -S -x "$BIN_PATH"
fi
cp "$ROOT/Resources/Info.plist" "$APP_DIR/Contents/Info.plist"
printf 'APPL????' > "$APP_DIR/Contents/PkgInfo"

if [ ! -f "$ROOT/Resources/AppIcon.icns" ]; then
    echo "==> 生成应用图标"
    if command -v swift >/dev/null 2>&1; then
        swift "$ROOT/scripts/make-icon.swift" "$ROOT/Resources/AppIcon.icns" || echo "警告：图标生成失败，将使用默认图标"
    fi
fi
if [ -f "$ROOT/Resources/AppIcon.icns" ]; then
    cp "$ROOT/Resources/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"
fi
for lproj in "$ROOT"/Resources/*.lproj; do
    [ -d "$lproj" ] || continue
    cp -R "$lproj" "$APP_DIR/Contents/Resources/"
done

# 独立做常量提取，避免 Debug 模式的分文件索引与整模块输出冲突。
# 临时目录也不会再进入 SwiftPM 编译参数，重复打包可复用原有增量构建。
sources=()
while IFS= read -r -d '' path; do
    sources+=("$path")
done < <(find "$ROOT/Sources/DeskGlow" -name '*.swift' -print0)
swiftc -typecheck -whole-module-optimization -parse-as-library -module-name DeskGlow \
    -sdk "$DESKGLOW_SDK" -target "$(uname -m)-apple-macosx13.0" \
    -const-gather-protocols-list "$CONST_TMP/protocols.json" \
    -emit-const-values-path "$CONST_TMP/appintents.constvalues" "${sources[@]}"
python3 "$ROOT/scripts/generate-appintents-metadata.py" "$CONST_TMP/appintents.constvalues" "$APP_DIR/Contents/Resources"

python3 "$ROOT/scripts/check-localizations.py" --app "$APP_DIR"
deskglow_sign_bundle "$APP_DIR"
deskglow_publish_bundle "$APP_DIR" "$OUTPUT"
if [ "$CONFIG" = release ]; then
    deskglow_publish_bundle "$CONST_TMP/$APP_NAME.app.dSYM" "$OUTPUT.dSYM"
fi
echo ""
echo "构建完成：$OUTPUT"
echo "运行方式：open \"$OUTPUT\""
