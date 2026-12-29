#!/bin/bash
# 只读检查本项目当前版本的安装包，不安装或启动主应用。
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/scripts/swift-sdk.sh"
source "$ROOT/scripts/bundle-tools.sh"
TMP="$(mktemp -d)"
MOUNT="$TMP/DeskGlow"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT/Resources/Info.plist")"
DMG="$ROOT/dist/DeskGlow-$VERSION.dmg"
mounted=0
deskglow_unmount_check() {
    if [ "$mounted" = "1" ]; then
        hdiutil detach "$MOUNT" -quiet || { echo "请检查未卸载的只读镜像 $MOUNT" >&2; return 1; }
    fi
    rm -rf "$TMP"
}
trap deskglow_unmount_check EXIT
swiftc -sdk "$DESKGLOW_SDK" -target "${DESKGLOW_TEST_ARCH:-$(uname -m)}-apple-macosx13.0" \
    "$ROOT/scripts/bundle-checks/main.swift" -o "$TMP/check-saver"
(cd "$ROOT/dist" && shasum -a 256 -c "$(basename "$DMG").sha256")
hdiutil verify "$DMG" -quiet
mkdir -p "$MOUNT"
hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$MOUNT" -quiet "$DMG"
mounted=1
APP="$MOUNT/DeskGlow.app"
SAVER="$MOUNT/Extras/DeskGlow.saver"
test "$(readlink "$MOUNT/Applications")" = "/Applications"
for bundle in "$APP" "$SAVER"; do
    codesign --verify --strict --all-architectures --deep --verbose=2 "$bundle"
    info="$bundle/Contents/Info.plist"
    plutil -lint "$info"
    test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$info")" = "$VERSION"
    test "$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$info")" = "13.0"
    binary="$bundle/Contents/MacOS/$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$info")"
    test -x "$binary"
    file "$binary"
    for cpu in "${DESKGLOW_ARCHS[@]}"; do
        lipo -verify_arch "$cpu" "$binary"
    done
    lipo -verify_arch "${DESKGLOW_TEST_ARCH:-$(uname -m)}" "$binary"
    architectures="$(lipo -archs "$binary" | tr ' ' '\n' | sort)"
    test "$architectures" = "${first_architectures:-$architectures}"
    first_architectures="$architectures"
done
if [ -d "$ROOT/build/DeskGlow.app.dSYM" ] && [ "${CONFIG:-release}" = release ]; then
    test "$(dwarfdump --uuid "$APP/Contents/MacOS/DeskGlow" | awk '{print $2,$3}' | sort)" = \
         "$(dwarfdump --uuid "$ROOT/build/DeskGlow.app.dSYM" | awk '{print $2,$3}' | sort)"
fi
diff -qr "$ROOT/build/DeskGlow.app" "$APP"
diff -qr "$ROOT/dist/DeskGlow.saver" "$SAVER"
python3 "$ROOT/scripts/check-localizations.py" --app "$APP"
"$TMP/check-saver" "$SAVER"
hdiutil detach "$MOUNT" -quiet
mounted=0
echo "DeskGlow $VERSION 镜像、签名、资源和包内容检查通过，已卸载镜像"
