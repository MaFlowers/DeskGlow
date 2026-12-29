import Foundation
import AVFoundation
import CoreGraphics
import ImageIO

struct WallpaperMetadata: Sendable {
    var kind: WallpaperKind
    var pixelWidth: Int
    var pixelHeight: Int
    var fileSize: Int64
    var duration: Double?
}

/// 管理本地壁纸库目录（导入、扫描、元数据读取、删除）。
final class WallpaperLibrary: @unchecked Sendable {
    let rootURL: URL
    let libraryURL: URL
    let cacheURL: URL
    let stateURL: URL

    private let fileManager = FileManager.default

    convenience init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        self.init(rootURL: base.appendingPathComponent("DeskGlow", isDirectory: true))
    }

    init(rootURL: URL) {
        self.rootURL = rootURL.standardizedFileURL.resolvingSymlinksInPath()
        let rootURL = self.rootURL
        libraryURL = rootURL.appendingPathComponent("Library", isDirectory: true)
        cacheURL = rootURL.appendingPathComponent("Thumbnails", isDirectory: true)
        stateURL = rootURL.appendingPathComponent("state.json")
    }
    func ensureDirectories() {
        for url in [rootURL, libraryURL, cacheURL] {
            do {
                try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
            } catch {
                Log.library.error("创建目录失败 dir=\(url.lastPathComponent, privacy: .public) error=\(error.localizedDescription, privacy: .public)")
            }
        }
    }

    // MARK: - 元数据

    static func probe(url: URL) async -> WallpaperMetadata? {
        guard let kind = WallpaperMedia.kind(for: url) else { return nil }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { Int64($0) } ?? 0

        switch kind {
        case .image:
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any] else {
                Log.library.error("读取图片元数据失败 file=\(url.lastPathComponent, privacy: .public)")
                return nil
            }
            let width = properties[kCGImagePropertyPixelWidth as String] as? Int ?? 0
            let height = properties[kCGImagePropertyPixelHeight as String] as? Int ?? 0
            guard width > 0, height > 0 else { return nil }
            // EXIF 5–8 的显示方向旋转了 90°，与缩略图和桌面渲染保持一致。
            let rotated = (5...8).contains(properties[kCGImagePropertyOrientation as String] as? Int ?? 1)
            return WallpaperMetadata(kind: .image, pixelWidth: rotated ? height : width, pixelHeight: rotated ? width : height, fileSize: size, duration: nil)

        case .video:
            let asset = AVURLAsset(url: url)
            guard let track = try? await asset.loadTracks(withMediaType: .video).first else {
                Log.library.error("读取视频轨道失败 file=\(url.lastPathComponent, privacy: .public)")
                return nil
            }
            let naturalSize = (try? await track.load(.naturalSize)) ?? .zero
            let transform = (try? await track.load(.preferredTransform)) ?? .identity
            let transformed = naturalSize.applying(transform)
            guard transformed.width.isFinite, transformed.height.isFinite,
                  abs(transformed.width) <= CGFloat(Int32.max), abs(transformed.height) <= CGFloat(Int32.max) else { return nil }
            let width = Int(abs(transformed.width).rounded())
            let height = Int(abs(transformed.height).rounded())
            let duration = (try? await asset.load(.duration)).map { CMTimeGetSeconds($0) } ?? 0
            return WallpaperMetadata(
                kind: .video,
                pixelWidth: width,
                pixelHeight: height,
                fileSize: size,
                duration: duration.isFinite && duration > 0 ? duration : nil
            )
        }
    }

    // MARK: - 文件边界

    private static let fileKeys: Set<URLResourceKey> = [
        .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey
    ]

    private static func contains(_ url: URL, in base: URL) -> Bool {
        let path = url.standardizedFileURL.path
        let parent = base.standardizedFileURL.path
        return path == parent || path.hasPrefix(parent == "/" ? "/" : parent + "/")
    }

    /// 用户选择目录与导入配置共用同一套检查。离线卷仍允许保留，恢复挂载后再核对。
    func subscriptionFolder(path: String) -> URL? {
        guard path.hasPrefix("/"), !path.contains("\0") else { return nil }
        let url = URL(fileURLWithPath: path, isDirectory: true)
            .standardizedFileURL.resolvingSymlinksInPath().standardizedFileURL
        guard url.path != "/", !Self.contains(url, in: rootURL) else { return nil }
        return url
    }

    func normalizedSubscriptions(_ subscriptions: [FolderSubscription]) -> [FolderSubscription] {
        var seen = Set<String>()
        return subscriptions.compactMap { item in
            guard let path = subscriptionFolder(path: item.path)?.path, seen.insert(path).inserted else { return nil }
            var copy = item
            copy.path = path
            return copy
        }
    }

    func relativePath(of url: URL, in base: URL) -> String {
        let prefix = base.standardizedFileURL.path
        let path = url.standardizedFileURL.path
        return path.hasPrefix(prefix + "/") ? String(path.dropFirst(prefix.count + 1)) : url.lastPathComponent
    }

    /// 不信任配置里旧机器的绝对 URL。库内记录只按相对路径重建，外部引用永远只读。
    func localURL(for source: WallpaperSource) -> URL? {
        let url: URL
        switch source {
        case .library(let relative):
            let parts = relative.split(separator: "/", omittingEmptySubsequences: false)
            guard !parts.isEmpty, parts.allSatisfy({ !$0.isEmpty && $0 != ".." && !$0.hasPrefix(".") && !$0.contains("\0") }) else { return nil }
            url = libraryURL.appendingPathComponent(relative, isDirectory: false)
        case .external(let path):
            guard path.hasPrefix("/"), !path.contains("\0") else { return nil }
            url = URL(fileURLWithPath: path, isDirectory: false).standardizedFileURL
        }
        return WallpaperMedia.kind(for: url) == nil ? nil : url
    }

    func localRecord(_ item: Wallpaper) -> Wallpaper? {
        guard let url = localURL(for: item.source), let kind = WallpaperMedia.kind(for: url) else { return nil }
        var copy = item
        copy.url = url
        copy.kind = kind
        let parent = url.deletingLastPathComponent()
        copy.folderPath = parent.path == libraryURL.path ? nil : parent.path
        copy.folderName = copy.folderPath == nil ? nil : parent.lastPathComponent
        return copy
    }

    /// 对真正要改动的文件再检查一次，防止符号链接或指向同名目录的记录。
    func managedFile(for item: Wallpaper) -> URL? {
        guard case .library = item.source, let url = localURL(for: item.source),
              item.url.isFileURL, url.path == item.url.standardizedFileURL.path,
              isSafeDestination(url), Self.regularFile(at: url) != nil else { return nil }
        return url
    }

    private func isSafeDestination(_ url: URL) -> Bool {
        guard Self.contains(url, in: libraryURL), url.path != libraryURL.path else { return false }
        // 对不存在的目标也检查所有已存在的祖先目录（包括断开的符号链接）。
        var component = url
        while component.path != rootURL.path {
            if (try? component.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true { return false }
            let parent = component.deletingLastPathComponent()
            guard parent.path != component.path else { return false }
            component = parent
        }
        return true
    }

    private static func regularFile(at url: URL) -> URLResourceValues? {
        guard let values = try? url.resourceValues(forKeys: fileKeys),
              values.isRegularFile == true, values.isSymbolicLink != true else { return nil }
        return values
    }

    // MARK: - 增量扫描

    struct ScanResult: Sendable {
        var items: [Wallpaper]
        var syncedFolders = Set<UUID>()
        var inaccessibleFolders = 0
    }

    private struct Candidate: Sendable {
        var url: URL
        var source: WallpaperSource
        var previous: Wallpaper?
        var modifiedAt: Date?
        var size: Int64
    }

    /// 目录不可读和目录为空是两种情况。未挂载的卷及未完成的枚举不能清空收藏与播放列表。
    private func enumerate(_ folder: URL, visit: (URL, URLResourceValues) -> Void) -> Bool {
        var complete = true
        guard folder.isFileURL, fileManager.isReadableFile(atPath: folder.path),
              (try? folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
              let enumerator = fileManager.enumerator(
                at: folder, includingPropertiesForKeys: Array(Self.fileKeys),
                options: [.skipsHiddenFiles, .skipsPackageDescendants],
                errorHandler: { _, _ in complete = false; return true }
              ) else { return false }
        for case let url as URL in enumerator {
            if Task.isCancelled { return false }
            if url.standardizedFileURL.path == rootURL.standardizedFileURL.path {
                enumerator.skipDescendants()
                continue
            }
            guard WallpaperMedia.kind(for: url) != nil, let values = Self.regularFile(at: url) else { continue }
            visit(url, values)
        }
        return complete
    }

    func scan(existing: [Wallpaper], subscriptions: [FolderSubscription], excluded: Set<WallpaperSource> = [],
              includeLibrary: Bool = true, includeSubscriptions: Bool = true) async -> ScanResult {
        let bySource = Dictionary(existing.lazy.map { ($0.source, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<WallpaperSource>()
        var result = ScanResult(items: [])
        var candidates: [Candidate] = []

        func collect(_ url: URL, _ values: URLResourceValues, source: WallpaperSource) {
            guard !excluded.contains(source), seen.insert(source).inserted else { return }
            let previous = bySource[source]
            let size = Int64(values.fileSize ?? 0)
            if let item = previous, item.fileModifiedAt != nil, item.fileModifiedAt == values.contentModificationDate,
               item.fileSize == size, item.pixelWidth > 0, item.pixelHeight > 0 {
                result.items.append(item)
            } else {
                candidates.append(Candidate(url: url, source: source, previous: previous, modifiedAt: values.contentModificationDate, size: size))
            }
        }

        var keepLibrary = !includeLibrary
        if includeLibrary {
            let complete = enumerate(libraryURL) { url, values in
                collect(url, values, source: .library(relativePath: relativePath(of: url, in: libraryURL)))
            }
            if !complete { keepLibrary = true; result.inaccessibleFolders += 1 }
        }

        var unavailable: [URL] = []
        if includeSubscriptions {
            for sub in subscriptions {
                guard let folder = subscriptionFolder(path: sub.path) else {
                    result.inaccessibleFolders += 1
                    continue
                }
                guard sub.isEnabled else { unavailable.append(folder); continue }
                let complete = enumerate(folder) { url, values in
                    collect(url, values, source: .external(path: url.standardizedFileURL.path))
                }
                if complete {
                    result.syncedFolders.insert(sub.id)
                } else {
                    unavailable.append(folder)
                    result.inaccessibleFolders += 1
                }
            }
        }
        for item in existing where !seen.contains(item.source) && !excluded.contains(item.source) {
            switch item.source {
            case .library:
                if keepLibrary { result.items.append(item) }
            case .external:
                if !includeSubscriptions || unavailable.contains(where: { Self.contains(item.url, in: $0) }) {
                    result.items.append(item)
                }
            }
        }

        // 保持有限的并发量。替换文件保留用户元数据，重新读取尺寸、时长和主色。
        let probed = await withTaskGroup(of: Wallpaper?.self) { group in
            var pending = candidates.makeIterator()
            func enqueue() {
                if !Task.isCancelled, let candidate = pending.next() {
                    group.addTask { await self.probeCandidate(candidate) }
                }
            }
            for _ in 0..<4 { enqueue() }
            var items: [Wallpaper] = []
            while let value = await group.next() {
                if let item = value { items.append(item) }
                enqueue()
            }
            return items
        }
        result.items.append(contentsOf: probed)
        result.items.sort {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.url.path < $1.url.path : order == .orderedAscending
        }
        return result
    }

    private func probeCandidate(_ candidate: Candidate) async -> Wallpaper? {
        let url = candidate.url
        let metadata = await Self.probe(url: url)
        guard metadata != nil || candidate.previous != nil else { return nil }
        var item = candidate.previous ?? Wallpaper(
            id: UUID(), name: url.deletingPathExtension().lastPathComponent, url: url,
            kind: metadata?.kind ?? .image, source: candidate.source,
            pixelWidth: 0, pixelHeight: 0, fileSize: candidate.size, duration: nil,
            folderName: nil, folderPath: nil, dateAdded: Date()
        )
        if item.fileModifiedAt != nil || item.fileSize != candidate.size {
            item.dominantColorHex = nil
            item.colorFamilyRaw = nil
        }
        item.fileModifiedAt = candidate.modifiedAt
        item.fileSize = candidate.size
        item.pixelWidth = metadata?.pixelWidth ?? 0
        item.pixelHeight = metadata?.pixelHeight ?? 0
        item.duration = metadata?.duration
        return localRecord(item)
    }

    // MARK: - 导入

    struct ImportResult: Sendable {
        var copied: [URL] = []
        var skipped: [URL] = []
        var renamed = 0
        var failed = 0
        var duplicates: Int { skipped.count }

        mutating func append(_ other: Self) {
            copied.append(contentsOf: other.copied)
            skipped.append(contentsOf: other.skipped)
            renamed += other.renamed
            failed += other.failed
        }
    }

    func importItems(_ urls: [URL]) -> ImportResult {
        var result = ImportResult()
        for rawURL in urls where rawURL.isFileURL {
            if Task.isCancelled { break }
            let accessed = rawURL.startAccessingSecurityScopedResource()
            defer { if accessed { rawURL.stopAccessingSecurityScopedResource() } }
            let url = rawURL.standardizedFileURL.resolvingSymlinksInPath()
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
                result.failed += 1
                continue
            }
            // 不把图库、缓存或其父目录中的 DeskGlow 数据目录再递归复制回自身。
            if Self.contains(url, in: rootURL) {
                if Self.contains(url, in: libraryURL), Self.regularFile(at: url) != nil {
                    result.skipped.append(url)
                }
                continue
            }
            if isDirectory.boolValue {
                guard url.path != "/" else { result.failed += 1; continue }
                let destination = libraryURL.appendingPathComponent(url.lastPathComponent, isDirectory: true)
                let complete = enumerate(url) { file, _ in
                    copyIfNeeded(from: file, to: destination.appendingPathComponent(relativePath(of: file, in: url)), result: &result)
                }
                if !complete { result.failed += 1 }
            } else if WallpaperMedia.kind(for: url) != nil {
                copyIfNeeded(from: url, to: libraryURL.appendingPathComponent(url.lastPathComponent), result: &result)
            }
        }
        return result
    }

    private func numberedURL(_ url: URL, _ number: Int) -> URL {
        guard number > 1 else { return url }
        return url.deletingPathExtension().appendingPathExtension(String(number)).appendingPathExtension(url.pathExtension)
    }

    private func copyIfNeeded(from source: URL, to destination: URL, result: inout ImportResult) {
        guard let info = Self.regularFile(at: source), (info.fileSize ?? 0) > 0, isSafeDestination(destination) else {
            result.failed += 1
            return
        }
        let parent = destination.deletingLastPathComponent()
        do {
            try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
            for index in 1...999 {
                guard !Task.isCancelled else { return }
                let candidate = numberedURL(destination, index)
                if fileManager.fileExists(atPath: candidate.path) {
                    // 同名同大小并不能说明内容相同。也要检查上一次重名导入生成的 .2、.3 等副本。
                    if let existing = Self.regularFile(at: candidate), info.fileSize == existing.fileSize,
                       fileManager.contentsEqual(atPath: source.path, andPath: candidate.path) {
                        result.skipped.append(candidate)
                        return
                    }
                    continue
                }
                let staging = parent.appendingPathComponent(".import-\(UUID().uuidString)")
                defer { try? fileManager.removeItem(at: staging) }
                try fileManager.copyItem(at: source, to: staging)
                guard !Task.isCancelled else { return }
                try fileManager.moveItem(at: staging, to: candidate)
                result.copied.append(candidate)
                if index > 1 { result.renamed += 1 }
                return
            }
        } catch {
            Log.library.error("导入失败 file=\(source.lastPathComponent, privacy: .private) error=\(error.localizedDescription, privacy: .private)")
        }
        result.failed += 1
    }

    // MARK: - 移除与撤销

    /// 暂存文件与图库在同一卷，移除大视频也无需在主线程复制。撤销窗口结束时释放暂存文件。
    final class Removal {
        let url: URL
        var keepForRecovery = false
        init(url: URL) { self.url = url }
        deinit {
            if !keepForRecovery { try? FileManager.default.removeItem(at: url) }
        }
    }

    func stageRemoval(_ wallpaper: Wallpaper) throws -> Removal {
        guard let source = managedFile(for: wallpaper) else { throw CocoaError(.fileWriteNoPermission) }
        let directory = rootURL.appendingPathComponent(".Removed", isDirectory: true)
        guard (try? directory.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true else {
            throw CocoaError(.fileWriteNoPermission)
        }
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let backup = directory.appendingPathComponent(UUID().uuidString).appendingPathExtension(source.pathExtension)
        try fileManager.moveItem(at: source, to: backup)
        return Removal(url: backup)
    }

    func restore(_ removal: Removal, for wallpaper: Wallpaper) throws -> Wallpaper {
        // 遇到权限变化或同名新文件时绝不先删除目标；恢复失败时保留暂存文件以便手动找回。
        removal.keepForRecovery = true
        guard case .library = wallpaper.source, let url = localURL(for: wallpaper.source), isSafeDestination(url) else {
            throw CocoaError(.fileWriteNoPermission)
        }
        try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        for index in 1...999 {
            let target = numberedURL(url, index)
            guard !fileManager.fileExists(atPath: target.path) else { continue }
            try fileManager.moveItem(at: removal.url, to: target)
            var item = wallpaper
            item.url = target
            item.source = .library(relativePath: relativePath(of: target, in: libraryURL))
            if index > 1 { item.name = target.deletingPathExtension().lastPathComponent }
            return item
        }
        throw CocoaError(.fileWriteFileExists)
    }

    private func directorySize(_ url: URL) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey], options: [.skipsHiddenFiles]) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in enumerator {
            guard let values = try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]), values.isRegularFile == true else { continue }
            let size = values.fileSize ?? 0
            total += Int64(size)
        }
        return total
    }

    var storageBreakdown: (library: Int64, thumbnails: Int64, stills: Int64) {
        let libraryBytes = directorySize(libraryURL)
        let thumbBytes = directorySize(cacheURL)
        let stillBytes = directorySize(rootURL.appendingPathComponent("DesktopStill", isDirectory: true))
        return (libraryBytes, thumbBytes, stillBytes)
    }

}
