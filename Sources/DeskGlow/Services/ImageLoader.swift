import AppKit
import ImageIO
import os

/// 桌面图片加载：按屏幕分辨率下采样并做内存缓存，避免加载原始超大图。
enum ImageLoader {
    /// 超过该大小的图片不再按原始尺寸解码，改为降级加载（更小的目标像素）。
    static let maxFileBytes = 80 * 1024 * 1024
    /// 降级加载时使用的最大目标像素，避免一次性解码超大图导致内存峰值。
    static let degradedMaxPixel = 4096

    /// 加载失败原因，用于界面提示与健康检查。
    enum LoadFailure: String, Sendable {
        /// 文件不存在或已被移除
        case missing
        /// 文件为空（0 字节）
        case empty
        /// 文件超过 `maxFileBytes` 且降级加载也失败
        case tooLarge
        /// 无法创建图像源（格式不支持或文件头损坏）
        case unreadable
        /// 图像源可用但解码失败（数据损坏）
        case decodeFailed
    }

    struct LoadResult: Sendable {
        var image: NSImage?
        /// 原始 CGImage（保留原始色彩空间与 HDR contentHeadroom），供桌面图层直接渲染
        var cgImage: CGImage?
        var failure: LoadFailure?
        /// 是否使用了降级加载（文件超过 `maxFileBytes`）
        var degraded: Bool = false
    }

    // 同一次缓存命中始终能取得配对的 NSImage 和带色彩信息的 CGImage。
    private final class CachedResult {
        let result: LoadResult
        init(_ result: LoadResult) { self.result = result }
    }

    // 仅在命中、插入和清空时持锁。磁盘读取和图像解码都在锁外执行。
    private static let cache = OSAllocatedUnfairLock(uncheckedState: {
        let cache = NSCache<NSString, CachedResult>()
        cache.countLimit = 12
        cache.totalCostLimit = 256 * 1024 * 1024
        return cache
    }())

    static func load(url: URL, maxPixel: Int) -> NSImage? {
        loadResult(url: url, maxPixel: maxPixel).image
    }

    /// 加载图片并给出失败原因；超大文件会降级到 `degradedMaxPixel` 再试一次。
    static func loadResult(url: URL, maxPixel: Int) -> LoadResult {
        let file = URL(fileURLWithPath: url.path, isDirectory: false)
        let values = try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let fileSize = values?.fileSize ?? 0
        if fileSize == 0 {
            let exists = FileManager.default.fileExists(atPath: url.path)
            return LoadResult(image: nil, failure: exists ? .empty : .missing)
        }

        let oversized = fileSize > ImageLoader.maxFileBytes
        let targetPixel = max(1, oversized ? min(maxPixel, ImageLoader.degradedMaxPixel) : maxPixel)
        let stamp = values?.contentModificationDate?.timeIntervalSinceReferenceDate ?? 0
        let key = "\(file.path)#\(fileSize)#\(stamp)#\(targetPixel)"
        if let cached = cache.withLock({ $0.object(forKey: key as NSString)?.result }) { return cached }

        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return LoadResult(image: nil, failure: oversized ? .tooLarge : .unreadable)
        }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: targetPixel,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true
        ]
        if let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
            let image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
            let cost = cgImage.bytesPerRow * cgImage.height
            let result = LoadResult(image: image, cgImage: cgImage, degraded: oversized)
            cache.withLock { $0.setObject(CachedResult(result), forKey: key as NSString, cost: cost) }
            return result
        }
        return LoadResult(image: nil, failure: oversized ? .tooLarge : .decodeFailed)
    }

    static func clearCache() {
        cache.withLock { $0.removeAllObjects() }
    }
}


/// 同一时刻只解码一张桌面大图。多个同分辨率屏幕共享缓存，切换时尚未开始的旧请求直接丢弃。
actor DesktopImageDecoder {
    static let shared = DesktopImageDecoder()

    func decode(url: URL, maxPixel: Int) -> ImageLoader.LoadResult? {
        guard !Task.isCancelled else { return nil }
        return autoreleasepool { ImageLoader.loadResult(url: url, maxPixel: maxPixel) }
    }
}
