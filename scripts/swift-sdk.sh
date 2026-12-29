#!/bin/bash
# 供 SwiftPM、独立自检与屏保共用。不覆盖调用者明确指定的 SDK。
# 部分 Command Line Tools 安装缺少 SwiftUIMacros 插件，而新版 SDK 的 SwiftUI
# 已将 @State 等属性包装器改为宏实现，直接编译会报 "plugin for module 'SwiftUIMacros' not found"。
# 检测到这种情况时，自动回退到仍使用属性包装器实现的旧版 SDK。
deskglow_resolve_sdk() {
    local default_sdk frontend plugins_dir sdk_dir candidate
    default_sdk="$(xcrun --show-sdk-path 2>/dev/null || true)"
    [ -n "$default_sdk" ] || return 0
    grep -q 'module: "SwiftUIMacros", type: "StateMacro"' \
        "$default_sdk/System/Library/Frameworks/SwiftUICore.framework/Modules/SwiftUICore.swiftmodule/arm64e-apple-macos.swiftinterface" 2>/dev/null || return 0

    frontend="$(xcrun --find swift-frontend 2>/dev/null || true)"
    if [ -n "$frontend" ]; then
        plugins_dir="$(cd "$(dirname "$frontend")/../lib/swift/host/plugins" 2>/dev/null && pwd || true)"
        if [ -n "$plugins_dir" ] && [ -f "$plugins_dir/libSwiftUIMacros.dylib" ]; then
            return 0
        fi
    fi

    candidate=""
    while IFS= read -r sdk_dir; do
        [ -d "$sdk_dir" ] || continue
        [ -L "$sdk_dir" ] && continue
        if ! grep -q 'module: "SwiftUIMacros", type: "StateMacro"' \
            "$sdk_dir/System/Library/Frameworks/SwiftUICore.framework/Modules/SwiftUICore.swiftmodule/arm64e-apple-macos.swiftinterface" 2>/dev/null; then
            candidate="$sdk_dir"
            break
        fi
    done < <(printf '%s\n' /Library/Developer/CommandLineTools/SDKs/MacOSX*.sdk | sort -rV)

    if [ -n "$candidate" ]; then
        echo "提示：当前工具链缺少 SwiftUIMacros 插件，改用 SDK：$candidate" >&2
        DESKGLOW_SDK="$candidate"
    fi
}

if [ -z "${DESKGLOW_SDK:-}" ]; then
    DESKGLOW_SDK="$(xcrun --show-sdk-path)"
    deskglow_resolve_sdk
fi
