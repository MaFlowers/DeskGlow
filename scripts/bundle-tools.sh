#!/bin/bash
# 应用与屏保均先完成组装与签名检查，再替换上次构建产物。
DESKGLOW_ARCHS=("$(uname -m)")
case "${DESKGLOW_UNIVERSAL:-0}" in
    0) ;;
    1) DESKGLOW_ARCHS=(arm64 x86_64) ;;
    *) echo "DESKGLOW_UNIVERSAL 应为 0 或 1" >&2; exit 1 ;;
esac

deskglow_merge_binaries() {
    local destination="$1" arch
    shift
    if [ "$#" -eq 1 ]; then
        cp "$1" "$destination"
    else
        lipo -create "$@" -output "$destination"
    fi
    for arch in "${DESKGLOW_ARCHS[@]}"; do
        lipo -verify_arch "$arch" "$destination"
    done
}

deskglow_sign_bundle() {
    local bundle="$1" identity
    plutil -lint "$bundle/Contents/Info.plist"
    identity="${CODE_SIGN_IDENTITY:-}"
    if [ -z "$identity" ]; then
        identity="$(security find-identity -v -p codesigning 2>/dev/null | awk '/Apple Development/ && !found {print $2; found=1}' || true)"
    fi
    if [ -n "$identity" ] && [ "$identity" != "-" ]; then
        echo "==> 使用指定或本机开发证书签名"
        if ! codesign --force --options runtime --sign "$identity" "$bundle"; then
            if [ -n "${CODE_SIGN_IDENTITY:-}" ]; then return 1; fi
            echo "警告：自动选择的开发证书不可用，改用 ad-hoc 签名" >&2
            codesign --force --sign - "$bundle"
        fi
    else
        echo "==> 使用 ad-hoc 本地签名"
        codesign --force --sign - "$bundle"
    fi
    codesign --verify --all-architectures --deep --strict "$bundle"
}

deskglow_publish_bundle() {
    local source="$1" destination="$2" prior
    prior="$(mktemp -d "$(dirname "$destination")/.previous.XXXXXXXX")"
    if [ -e "$destination" ] || [ -L "$destination" ]; then
        mv "$destination" "$prior/bundle" || { rmdir "$prior"; return 1; }
    fi
    if mv "$source" "$destination"; then
        rm -rf "$prior"
    else
        if [ -e "$prior/bundle" ] || [ -L "$prior/bundle" ]; then
            mv "$prior/bundle" "$destination" || echo "上次的构建保留在 $prior/bundle" >&2
        fi
        rmdir "$prior" 2>/dev/null || true
        return 1
    fi
}
