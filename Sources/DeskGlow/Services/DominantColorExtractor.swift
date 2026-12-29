import Foundation
import CoreGraphics
import ImageIO

/// 从图片或视频封面帧降采样提取主色调。所有方法均为非隔离纯函数，供后台任务调用。
enum DominantColorExtractor {
    nonisolated static func extract(for wallpaper: Wallpaper) -> DominantColorResult? {
        let cgImage: CGImage?
        switch wallpaper.kind {
        case .image:
            cgImage = downsampledCGImage(url: wallpaper.url, maxPixel: 96)
        case .video:
            cgImage = ThumbnailProvider.videoFrameSync(url: wallpaper.url, maxPixel: 96)
        }
        guard let cgImage else { return nil }
        return extract(from: cgImage)
    }

    nonisolated static func extract(from image: CGImage) -> DominantColorResult? {
        let sampleWidth = 64
        let sampleHeight = 64
        var buffer = [UInt8](repeating: 0, count: sampleWidth * sampleHeight * 4)
        guard let context = CGContext(
            data: &buffer,
            width: sampleWidth,
            height: sampleHeight,
            bitsPerComponent: 8,
            bytesPerRow: sampleWidth * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: sampleWidth, height: sampleHeight))

        var pixels: [(r: Int, g: Int, b: Int)] = []
        pixels.reserveCapacity(sampleWidth * sampleHeight)
        for index in stride(from: 0, to: buffer.count, by: 4) {
            let alpha = Int(buffer[index + 3])
            if alpha < 128 { continue }
            // premultipliedLast 下颜色已预乘 alpha，这里 alpha>=128 已接近不透明，直接取用
            pixels.append((r: Int(buffer[index]), g: Int(buffer[index + 1]), b: Int(buffer[index + 2])))
        }
        return DominantColor.analyze(pixels: pixels)
    }

    nonisolated private static func downsampledCGImage(url: URL, maxPixel: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
