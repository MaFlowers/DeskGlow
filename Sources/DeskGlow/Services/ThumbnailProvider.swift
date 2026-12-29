import AppKit
import AVFoundation
import ImageIO

import Combine

/// 内存缓存按解码后的字节数计费。只有请求的条目完成时才通知相应视图。
@MainActor
final class ThumbnailProvider {
    private let cacheURL: URL
    private let cacheManager: ThumbnailCacheManager?
    private let memory = NSCache<NSUUID, CGImage>()
    private var inFlight: [UUID: UUID] = [:]
    private let disk = DispatchQueue(label: "DeskGlow.ThumbnailFiles", qos: .utility)
    let changes = PassthroughSubject<UUID?, Never>()
    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "DeskGlow.ThumbnailQueue"
        queue.maxConcurrentOperationCount = 2
        queue.qualityOfService = .userInitiated
        return queue
    }()

    init(cacheURL: URL, cacheManager: ThumbnailCacheManager? = nil) {
        self.cacheURL = cacheURL
        self.cacheManager = cacheManager
        memory.countLimit = 160
        memory.totalCostLimit = 96 * 1024 * 1024
    }

    func image(for id: UUID) -> CGImage? {
        guard let image = memory.object(forKey: id as NSUUID) else { return nil }
        cacheManager?.noteAccess(id)
        return image
    }

    func evictFromMemory(_ ids: Set<UUID>) {
        for id in ids { memory.removeObject(forKey: id as NSUUID) }
    }

    func request(_ wallpaper: Wallpaper) {
        let id = wallpaper.id
        guard memory.object(forKey: id as NSUUID) == nil, inFlight[id] == nil else { return }
        let token = UUID()
        inFlight[id] = token
        let file = cacheURL.appendingPathComponent("\(id).jpg")
        let disk = self.disk
        queue.addOperation { [weak self] in
            let cached: CGImage? = disk.sync {
                guard let stamp = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                      stamp >= (wallpaper.fileModifiedAt ?? .distantPast) else { return nil }
                return Self.downsampledImage(url: file, maxPixel: 720)
            }
            let image = cached ?? Self.generate(wallpaper)
            let data = cached == nil ? image.flatMap { Self.jpegData(from: $0, quality: 0.82) } : nil
            Task { @MainActor [weak self] in
                guard let self, self.inFlight[id] == token else { return }
                self.inFlight[id] = nil
                if let image {
                    self.memory.setObject(image, forKey: id as NSUUID, cost: image.bytesPerRow * image.height)
                    self.cacheManager?.noteAccess(id)
                    if let data {
                        disk.async {
                            do { try data.write(to: file, options: .atomic) }
                            catch { Log.image.error("写入缩略图缓存失败 error=\(error.localizedDescription, privacy: .private)") }
                        }
                    }
                }
                self.changes.send(id)
            }
        }
    }

    nonisolated private static func generate(_ wallpaper: Wallpaper) -> CGImage? {
        switch wallpaper.kind {
        case .image: return downsampledImage(url: wallpaper.url, maxPixel: 720)
        case .video: return videoFrameSync(url: wallpaper.url, maxPixel: 720)
        }
    }

    func invalidateMemory(_ id: UUID) {
        inFlight[id] = nil
        memory.removeObject(forKey: id as NSUUID)
    }

    func remove(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        for id in ids {
            invalidateMemory(id)
            cacheManager?.forgetAccess(id)
        }
        let directory = cacheURL
        disk.async {
            for id in ids {
                try? FileManager.default.removeItem(at: directory.appendingPathComponent("\(id).jpg"))
            }
        }
    }

    func removeAll(clearDisk: Bool = false, completion: (@MainActor @Sendable () -> Void)? = nil) {
        queue.cancelAllOperations()
        memory.removeAllObjects()
        inFlight.removeAll()
        if clearDisk {
            let directory = cacheURL
            disk.async {
                // 只删除 DeskGlow 自己的标准缓存文件，保留无关文件与目录。
                let files = (try? FileManager.default.contentsOfDirectory(
                    at: directory, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]
                )) ?? []
                for url in files where CacheMaintenancePolicy.parseWallpaperID(from: url.lastPathComponent) != nil {
                    if (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                        try? FileManager.default.removeItem(at: url)
                    }
                }
                Task { @MainActor in completion?() }
            }
        } else { completion?() }
        // 仅屏幕上仍在显示的视图会重发请求。
        changes.send(nil)
    }

    // MARK: - 后台生成

    nonisolated static func videoFrameSync(url: URL, maxPixel: Int) -> CGImage? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPixel, height: maxPixel)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 1, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 1, preferredTimescale: 600)
        let time = CMTime(seconds: 0.5, preferredTimescale: 600)
        if let image = try? generator.copyCGImage(at: time, actualTime: nil) {
            return image
        }
        return try? generator.copyCGImage(at: .zero, actualTime: nil)
    }

    nonisolated static func downsampledImage(url: URL, maxPixel: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// 从视频中抽取一帧。`atSeconds` 为 nil 时使用默认封面时间（约 1.5 秒或时长的 10%）；
    /// 指定时间超出视频时长时自动回退到该时间点与时长之间较小的值。
    nonisolated static func videoFrame(url: URL, maxPixel: Int, atSeconds: Double? = nil) async -> CGImage? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPixel, height: maxPixel)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 1, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 1, preferredTimescale: 600)

        let duration = (try? await asset.load(.duration)).map { CMTimeGetSeconds($0) } ?? 0
        let seconds: Double
        if let atSeconds {
            let clamped = duration.isFinite && duration > 0 ? min(atSeconds, max(0, duration - 0.1)) : atSeconds
            seconds = max(0, clamped)
        } else if duration.isFinite && duration > 2 {
            seconds = min(1.5, duration * 0.1)
        } else {
            seconds = 0
        }
        let time = CMTime(seconds: seconds, preferredTimescale: 600)
        if let cgImage = try? await generator.image(at: time).image {
            return cgImage
        }
        return try? await generator.image(at: .zero).image
    }

    nonisolated static func jpegData(from image: CGImage, quality: Double) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data as CFMutableData,
            "public.jpeg" as CFString,
            1,
            nil
        ) else { return nil }
        let options: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
        CGImageDestinationAddImage(destination, image, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}
