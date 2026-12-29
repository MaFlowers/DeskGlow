#!/bin/bash
# 在 dist 下生成版本化的本地安装包，保留旧版本，校验成功才替换同版本镜像。
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$ROOT/build/DeskGlow.app"
DIST_DIR="$ROOT/dist"
"$ROOT/scripts/build-app.sh"
"$ROOT/scripts/build-screensaver.sh"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_DIR/Contents/Info.plist")"
SAVER_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$DIST_DIR/DeskGlow.saver/Contents/Info.plist")"
if ! [[ "$VERSION" =~ ^[0-9]+[.][0-9]+[.][0-9]+$ ]] || [ "$SAVER_VERSION" != "$VERSION" ]; then
    echo "错误：应用和屏保的版本号不匹配或格式有误" >&2
    exit 1
fi
DMG_PATH="$DIST_DIR/DeskGlow-$VERSION.dmg"
TMP="$(mktemp -d "$DIST_DIR/.package.XXXXXXXX")"
trap 'rm -rf "$TMP"' EXIT
STAGING="$TMP/Volume"
mkdir -p "$STAGING/Extras"
ditto "$APP_DIR" "$STAGING/DeskGlow.app"
ln -s /Applications "$STAGING/Applications"
ditto "$DIST_DIR/DeskGlow.saver" "$STAGING/Extras/DeskGlow.saver"
cat > "$STAGING/Extras/Read Me.txt" <<'EOF'
DeskGlow.saver 是可选屏保。使用壁纸应用无需安装屏保。
如需屏保，将它复制到 ~/Library/Screen Savers/，然后在系统设置中选择 DeskGlow。
屏保仅使用已复制到本机壁纸库的图片和视频，视频始终静音。

DeskGlow.saver is optional. To use it, copy it to ~/Library/Screen Savers/
and select DeskGlow in System Settings. Only files imported into the local
library are shown. Videos always play without sound.
EOF
echo "==> 打包并校验 DMG"
if diskutil image create from --help 2>&1 | grep 'volumeName' >/dev/null; then
    diskutil image create from --volumeName "DeskGlow $VERSION" --format UDZO "$STAGING" "$TMP/output.dmg"
else
    hdiutil create -volname "DeskGlow $VERSION" -srcfolder "$STAGING" -format UDZO "$TMP/output.dmg"
fi
hdiutil verify "$TMP/output.dmg"
checksum="$(shasum -a 256 "$TMP/output.dmg" | awk '{print $1}')"
printf '%s  %s\n' "$checksum" "$(basename "$DMG_PATH")" > "$TMP/output.sha256"
mv -f "$TMP/output.dmg" "$DMG_PATH"
mv -f "$TMP/output.sha256" "$DMG_PATH.sha256"
echo "DMG 已生成：$DMG_PATH"
echo "如需对外分发，请使用 Developer ID 证书签名并执行 Apple 公证。"
