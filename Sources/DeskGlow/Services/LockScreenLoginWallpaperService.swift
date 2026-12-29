import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// 锁屏与登录界面壁纸的公开能力服务。
///
/// 严格只使用公开 API：
/// - `NSWorkspace.shared.setDesktopImageURL`（公开桌面壁纸设置）；
/// - `x-apple.systempreferences:` 系统设置 URL Scheme 打开「墙纸」面板；
/// - 图像导出（PNG/JPEG/HEIC）到用户指定的位置。
///
/// 不写入 `/Library/Caches/com.apple.desktop.admin.png`，不执行 `osascript` 管理员提权，不调用任何私有框架接口。
@MainActor
enum LockScreenLoginWallpaperService {

    /// 将指定壁纸通过公开接口同步为 macOS 桌面背景（视频会先导出静态封面帧）。
    /// 这样锁屏界面以及默认跟随桌面外观的登录界面都能呈现对应图像。
    /// 返回最终写入系统桌面的图片 URL；失败抛出可读错误。
    @discardableResult
    static func syncToSystemDesktop(wallpaper: Wallpaper, stillFrameOffset: Double = 1.0) async throws -> URL {
        let imageURL: URL
        if wallpaper.kind == .image {
            guard FileManager.default.fileExists(atPath: wallpaper.url.path) else {
                throw ServiceError.sourceMissing
            }
            imageURL = wallpaper.url
        } else {
            imageURL = try await exportStillImage(for: wallpaper, stillFrameOffset: stillFrameOffset, toDirectory: nil)
        }

        let screens = NSScreen.screens
        guard !screens.isEmpty else {
            throw ServiceError.noScreen
        }
        for screen in screens {
            let options: [NSWorkspace.DesktopImageOptionKey: Any] = [
                .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
                .allowClipping: true
            ]
            try NSWorkspace.shared.setDesktopImageURL(imageURL, for: screen, options: options)
        }
        Log.desktop.info("已通过公开 API 同步系统桌面壁纸（供锁屏/登录界面联动）：\(imageURL.lastPathComponent, privacy: .public)")
        return imageURL
    }

    /// 导出壁纸的静态图像到指定目录（nil 表示写入应用自带的 DesktopStill 目录），返回导出文件 URL。
    @discardableResult
    static func exportStillImage(
        for wallpaper: Wallpaper,
        stillFrameOffset: Double = 1.0,
        toDirectory directory: URL?
    ) async throws -> URL {
        let targetDir = directory ?? defaultExportDirectory()
        try FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)

        let stem = sanitizedFileStem(wallpaper.shortName.isEmpty ? wallpaper.name : wallpaper.shortName)
        let outputURL = targetDir.appendingPathComponent("\(stem)-LoginCover.png")

        if wallpaper.kind == .image {
            if let cg = ImageLoader.load(url: wallpaper.url, maxPixel: 7680).flatMap({ cgImage(of: $0) }) {
                try writePNG(cgImage: cg, to: outputURL)
            } else {
                // 原样复制用户源文件为兜底
                if FileManager.default.fileExists(atPath: outputURL.path) {
                    try? FileManager.default.removeItem(at: outputURL)
                }
                try FileManager.default.copyItem(at: wallpaper.url, to: outputURL)
            }
        } else {
            guard let cg = await ThumbnailProvider.videoFrame(url: wallpaper.url, maxPixel: 3840, atSeconds: max(0, stillFrameOffset)) else {
                throw ServiceError.stillExtractionFailed
            }
            try writePNG(cgImage: cg, to: outputURL)
        }

        if directory != nil {
            NSWorkspace.shared.activateFileViewerSelecting([outputURL])
        }
        return outputURL
    }

    /// 弹出保存面板让用户选择导出位置，方便随后去系统设置「墙纸」面板手动添加。
    static func exportStillWithSavePanel(for wallpaper: Wallpaper, stillFrameOffset: Double = 1.0) async {
        let panel = NSSavePanel()
        panel.title = L10n.t("导出静态封面帧")
        panel.message = L10n.t("导出后可在「系统设置 → 墙纸」中点击「添加照片或文件」选用")
        let stem = sanitizedFileStem(wallpaper.shortName.isEmpty ? wallpaper.name : wallpaper.shortName)
        panel.nameFieldStringValue = "\(stem).png"
        panel.allowedContentTypes = [.png]
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            if wallpaper.kind == .image,
               let cg = ImageLoader.load(url: wallpaper.url, maxPixel: 7680).flatMap({ cgImage(of: $0) }) {
                try writePNG(cgImage: cg, to: url)
            } else if let cg = await ThumbnailProvider.videoFrame(url: wallpaper.url, maxPixel: 3840, atSeconds: max(0, stillFrameOffset)) {
                try writePNG(cgImage: cg, to: url)
            } else {
                throw ServiceError.stillExtractionFailed
            }
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch {
            Log.desktop.error("导出登录/锁屏封面帧失败：\(error.localizedDescription, privacy: .public)")
        }
    }

    /// 打开 macOS 系统设置「墙纸」面板。
    @discardableResult
    static func openSystemWallpaperSettings() -> Bool {
        for raw in LoginScreenWallpaperGuide.wallpaperSettingsURLStrings {
            if let url = URL(string: raw), NSWorkspace.shared.open(url) {
                return true
            }
        }
        // 最终兜底：直接打开「系统设置」App
        let settingsURL = URL(fileURLWithPath: "/System/Applications/System Settings.app")
        if FileManager.default.fileExists(atPath: settingsURL.path) {
            NSWorkspace.shared.open(settingsURL)
            return true
        }
        return false
    }

    // MARK: - 私有工具

    private static func defaultExportDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("DeskGlow/DesktopStill", isDirectory: true)
    }

    private static func cgImage(of image: NSImage) -> CGImage? {
        image.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    private static func writePNG(cgImage: CGImage, to url: URL) throws {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw ServiceError.stillExtractionFailed
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw ServiceError.stillExtractionFailed
        }
    }

    private static func sanitizedFileStem(_ raw: String) -> String {
        let illegal = CharacterSet(charactersIn: "/\\:?%*|\"<>")
        let cleaned = raw.components(separatedBy: illegal).joined(separator: "-").trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "DeskGlow-Wallpaper" : String(cleaned.prefix(80))
    }

    enum ServiceError: LocalizedError {
        case sourceMissing
        case noScreen
        case stillExtractionFailed

        var errorDescription: String? {
            switch self {
            case .sourceMissing:
                return L10n.t("壁纸源文件不存在，请先在健康检查中修复")
            case .noScreen:
                return L10n.t("当前未检测到可用显示器")
            case .stillExtractionFailed:
                return L10n.t("无法导出静态封面帧，请尝试其他壁纸")
            }
        }
    }
}
