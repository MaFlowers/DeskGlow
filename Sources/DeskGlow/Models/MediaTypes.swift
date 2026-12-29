import Foundation

// MARK: - 壁纸类型

enum WallpaperKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case image
    case video

    var id: String { rawValue }
}

// MARK: - 壁纸来源

enum WallpaperSource: Codable, Hashable, Sendable {
    case library(relativePath: String)
    case external(path: String)
}

// MARK: - 支持的媒体类型

enum WallpaperMedia {
    static let imageExtensions: Set<String> = [
        "jpg", "jpeg", "png", "heic", "heif", "webp", "tiff", "tif", "bmp", "gif"
    ]

    static let videoExtensions: Set<String> = [
        "mp4", "mov", "m4v"
    ]

    static func kind(for url: URL) -> WallpaperKind? {
        let ext = url.pathExtension.lowercased()
        if imageExtensions.contains(ext) { return .image }
        if videoExtensions.contains(ext) { return .video }
        return nil
    }

    static var allExtensions: [String] {
        Array(imageExtensions.union(videoExtensions)).sorted()
    }
}
