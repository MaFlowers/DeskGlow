import AppKit
import CoreGraphics
import CryptoKit
import ImageIO

/// 系统桌面只接受静态图片。统一在后台生成视频封面、跨屏裁切和拼贴，避免在退出或锁屏时阻塞主线程。
actor DesktopStillRenderer {
    static let shared = DesktopStillRenderer()
    private var lastAccess: [String: Date] = [:]

    struct Request: Sendable {
        let displays: [DisplayInfo]
        let perScreen: [String: Wallpaper]
        let span: Wallpaper?
        let collage: [Wallpaper]
        let fillMode: WallpaperFillMode
        let offset: Double
        let directory: URL

        init(plan: WallpaperWindowManager.Plan, displays: [DisplayInfo], offset: Double, directory: URL) {
            self.displays = displays
            self.offset = offset
            self.directory = directory
            let hasSpan = displays.count > 1 && plan.spanWallpaper?.kind == .image
            span = hasSpan ? plan.spanWallpaper : nil
            collage = Array(plan.collageWallpapers.prefix(4))
            fillMode = hasSpan || !collage.isEmpty ? .fill : plan.fillMode
            if !hasSpan, let image = plan.spanWallpaper {
                perScreen = Dictionary(uniqueKeysWithValues: displays.map { ($0.id, image) })
            } else {
                perScreen = plan.perScreen
            }
        }

        var renderKey: String {
            var keys = [fillMode.rawValue, "\(offset)"]
            if !collage.isEmpty { keys.append("collage"); keys += collage.map(\.renderKey) }
            else if let span { keys.append("span"); keys.append(span.renderKey) }
            for screen in displays {
                keys.append("\(screen.id)@\(screen.frame)@\(screen.scale)")
                if collage.isEmpty && span == nil { keys.append(perScreen[screen.id]?.renderKey ?? "-") }
            }
            return keys.joined(separator: "\n")
        }

        var targetIDs: Set<String> {
            Set(displays.compactMap { !collage.isEmpty || span != nil || perScreen[$0.id] != nil ? $0.id : nil })
        }
    }

    nonisolated private static func identifier(_ key: String) -> String {
        // 固定长度，避免超宽多屏布局或长文件名超过单个路径分量的长度限制。
        SHA256.hash(data: Data(key.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    func render(_ request: Request) async -> [String: URL] {
        let displays = request.displays
        let canvas = displays.reduce(CGRect.null) { $0.union($1.frame) }
        let maxScale = displays.map(\.scale).max() ?? 1
        let maxPixel = min(8192, displays.map { max($0.pixelWidth, $0.pixelHeight) }.max() ?? 2560)
        var outputs: [String: URL] = [:]
        var loadedSpan: CGImage?
        for display in displays {
            guard !Task.isCancelled else { return [:] }
            if !request.collage.isEmpty {
                let signature = request.collage.map(\.renderKey).joined(separator: "\n")
                    + "|\(display.pixelWidth)x\(display.pixelHeight)|\(request.offset)"
                let url = request.directory.appendingPathComponent("collage-\(Self.identifier(signature)).jpg")
                if cached(url) {
                    outputs[display.id] = url
                } else if let image = await makeCollage(items: request.collage, display: display, offset: request.offset) {
                    outputs[display.id] = save(image, to: url)
                }
            } else if let span = request.span {
                let signature = "\(span.renderKey)|\(canvas)|\(display.frame)|\(display.scale)"
                let url = request.directory.appendingPathComponent("span-\(span.id)-\(Self.identifier(signature)).jpg")
                if cached(url) {
                    outputs[display.id] = url
                    continue
                }
                if loadedSpan == nil {
                    let size = min(12288, Int(ceil(max(canvas.width, canvas.height) * maxScale)))
                    loadedSpan = ImageLoader.loadResult(url: span.url, maxPixel: size).cgImage
                }
                if let source = loadedSpan, let target = context(for: display) {
                    // 直接把原图画进单屏裁切区，不分配整张虚拟桌面大小的第二块位图。
                    target.scaleBy(x: CGFloat(target.width) / display.frame.width, y: CGFloat(target.height) / display.frame.height)
                    target.translateBy(x: -display.frame.minX, y: -display.frame.minY)
                    draw(source, filling: canvas, in: target)
                    if let image = target.makeImage() { outputs[display.id] = save(image, to: url) }
                }
            } else if let item = request.perScreen[display.id] {
                if item.kind == .image {
                    guard item.url.isFileURL, let source = CGImageSourceCreateWithURL(item.url as CFURL, nil),
                          CGImageSourceGetCount(source) > 0 else { continue }
                    outputs[display.id] = item.url
                } else {
                    let key = Self.identifier("\(item.renderKey)|\(request.offset)|\(maxPixel)")
                    let url = request.directory.appendingPathComponent("\(item.id)-\(key).jpg")
                    if cached(url) {
                        outputs[display.id] = url
                    } else if let image = await ThumbnailProvider.videoFrame(url: item.url, maxPixel: maxPixel, atSeconds: request.offset) {
                        outputs[display.id] = save(image, to: url)
                    }
                }
            }
        }
        return outputs
    }

    private func cached(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey]) else { return false }
        guard values.isRegularFile == true, values.isSymbolicLink != true, (values.fileSize ?? 0) > 0 else { return false }
        lastAccess[url.standardizedFileURL.path] = Date()
        return true
    }

    private func save(_ image: CGImage, to url: URL) -> URL? {
        guard !Task.isCancelled, let data = ThumbnailProvider.jpegData(from: image, quality: 0.93), !Task.isCancelled else { return nil }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            lastAccess[url.standardizedFileURL.path] = Date()
            return url
        } catch {
            Log.desktop.error("生成桌面静态图失败 error=\(error.localizedDescription, privacy: .private)")
            return nil
        }
    }

    enum Cleanup: Sendable {
        case all
        case changed(Set<UUID>)
        case composites
    }

    /// 与生成、命中缓存共用同一个 actor。不会按旧快照删除此后又被选中的封面。
    func cleanup(in directory: URL, keeping protected: Set<String>, mode: Cleanup, requestedAt: Date) {
        let fm = FileManager.default
        guard (try? directory.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true else { return }
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey]
        let files = (try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys))) ?? []
        let grace = requestedAt.addingTimeInterval(-60)
        for file in files where file.pathExtension == "jpg" {
            let path = file.standardizedFileURL.path
            guard !protected.contains(path), (lastAccess[path] ?? .distantPast) < requestedAt else { continue }
            let name = file.lastPathComponent
            let span = name.hasPrefix("span-")
            let collage = name.hasPrefix("collage-")
            let id = UUID(uuidString: String(name.dropFirst(span ? 5 : 0).prefix(36)))
            guard let info = try? file.resourceValues(forKeys: keys), info.isRegularFile == true, info.isSymbolicLink != true else { continue }
            switch mode {
            case .all:
                guard id != nil || collage else { continue }
            case .changed(let ids):
                guard let id, ids.contains(id) else { continue }
            case .composites:
                guard span || collage, (lastAccess[path] ?? .distantPast) < grace,
                      let date = info.contentModificationDate, date < grace else { continue }
            }
            try? fm.removeItem(at: file)
        }
        lastAccess = lastAccess.filter { $0.value >= grace }
    }

    private func context(for display: DisplayInfo) -> CGContext? {
        let width = display.pixelWidth, height = display.pixelHeight
        guard width > 0, height > 0, width <= 16384, height <= 16384,
              width * height <= 64_000_000, display.frame.width > 0, display.frame.height > 0 else { return nil }
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.interpolationQuality = .high
        return context
    }

    private func draw(_ image: CGImage, filling rect: CGRect, in context: CGContext) {
        let scale = max(rect.width / CGFloat(image.width), rect.height / CGFloat(image.height))
        let width = CGFloat(image.width) * scale, height = CGFloat(image.height) * scale
        context.saveGState()
        context.clip(to: rect)
        context.draw(image, in: CGRect(x: rect.midX - width / 2, y: rect.midY - height / 2, width: width, height: height))
        context.restoreGState()
    }

    private func makeCollage(items: [Wallpaper], display: DisplayInfo, offset: Double) async -> CGImage? {
        guard let context = context(for: display), !items.isEmpty else { return nil }
        let w = CGFloat(context.width) / 2, h = CGFloat(context.height) / 2
        let pixel = Int(ceil(max(w, h)))
        var frames: [UUID: CGImage] = [:]
        for index in 0..<4 {
            guard !Task.isCancelled else { return nil }
            let item = items[index % items.count]
            if frames[item.id] == nil {
                if item.kind == .image {
                    frames[item.id] = ImageLoader.loadResult(url: item.url, maxPixel: pixel).cgImage
                } else {
                    frames[item.id] = await ThumbnailProvider.videoFrame(url: item.url, maxPixel: pixel, atSeconds: offset)
                }
            }
            guard let image = frames[item.id] else { return nil }
            let rect = CGRect(x: index.isMultiple(of: 2) ? 0 : w, y: index < 2 ? h : 0, width: w, height: h)
            draw(image, filling: rect, in: context)
        }
        return context.makeImage()
    }
}
