import Foundation

/// 登录界面与锁屏壁纸能力评估模型（纯逻辑，便于自检）。
///
/// 设计原则（严格遵守公开 API 约束）：
/// 1. macOS 没有公开 API 可以直接设置「未登录时的登录窗口（Login Window）」壁纸；
/// 2. 桌面壁纸可通过 `NSWorkspace.setDesktopImageURL(_:forScreen:options:)`（公开 API）设置；
///    macOS 默认会让锁屏/登录窗口背景跟随桌面外观（用户可在系统设置中调整）；
/// 3. `/Library/Caches/com.apple.desktop.admin.png` 覆盖是私有实现细节，需管理员权限且会被系统重写，
///    本策略明确标记为「不采用」，代码中绝不执行写入或提权脚本。
struct LoginScreenWallpaperGuide: Equatable, Sendable {
    enum Method: String, CaseIterable, Sendable {
        /// 公开 API 同步桌面壁纸（间接驱动锁屏/登录跟随）
        case publicDesktopSync
        /// 跳转系统设置「墙纸」面板由用户手动确认
        case openSystemSettingsWallpaper
        /// 导出静态封面帧供用户在系统设置中选择
        case exportStillImage
        /// 私有文件覆盖（仅作为文档中的已排除方案存在，代码不会执行）
        case privateAdminPngOverride
    }

    /// 判断某种方案是否属于公开、安全、无需提权的支持路径。
    static func isPubliclySupported(_ method: Method) -> Bool {
        switch method {
        case .publicDesktopSync, .openSystemSettingsWallpaper, .exportStillImage:
            return true
        case .privateAdminPngOverride:
            return false
        }
    }

    /// 是否存在能直接设置登录窗口壁纸的官方公开 API。
    static let hasDirectPublicLoginWindowAPI: Bool = false

    /// 系统设置「墙纸」面板的公开 URL Scheme（新版 System Settings 与旧版 System Preferences 回退）。
    static let wallpaperSettingsURLStrings: [String] = [
        "x-apple.systempreferences:com.apple.Wallpaper-Settings.extension",
        "x-apple.systempreferences:com.apple.preference.desktopscreeneffect"
    ]

    /// 为给定的壁纸（图片或视频）决定是否可以直接同步为桌面背景：
    /// 桌面静态背景接口需要图片文件（视频先由封面帧服务导出静态图后再同步）。
    static func requiresStillExport(for kind: WallpaperKind) -> Bool {
        kind == .video
    }

    static func isValidImageExtension(_ pathExtension: String) -> Bool {
        ["jpg", "jpeg", "png", "heic", "heif", "webp", "tiff", "tif", "bmp", "gif"].contains(pathExtension.lowercased())
    }
}
