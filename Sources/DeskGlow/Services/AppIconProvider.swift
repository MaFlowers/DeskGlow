import AppKit

/// 应用图标缓存：按 bundleID 缓存 NSImage，避免每次视图刷新都重新向系统查询。
@MainActor
enum AppIconProvider {
    private static var cache: [String: NSImage] = [:]
    private static let fallback = NSWorkspace.shared.icon(for: .application)

    static func icon(for bundleID: String) -> NSImage {
        if let cached = cache[bundleID] { return cached }
        let image: NSImage
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            image = NSWorkspace.shared.icon(forFile: url.path)
        } else {
            image = fallback
        }
        cache[bundleID] = image
        return image
    }
}
