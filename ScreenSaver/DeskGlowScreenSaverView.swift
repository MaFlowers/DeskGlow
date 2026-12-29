import AppKit
import AVFoundation
import QuartzCore
import ScreenSaver

/// 保证 Info.plist 中的 NSPrincipalClass 与宿主能查到的 Objective-C 名称一致。
@objc(DeskGlowScreenSaverView)
final class DeskGlowScreenSaverView: ScreenSaverView {
    private let imageLayer = CALayer()
    private let playerLayer = AVPlayerLayer()
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var loadTask: Task<Void, Never>?
    private var items: [URL] = []
    private(set) var displayedURL: URL?
    private var nextIndex = 0

    var libraryURL: URL = {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return support.appendingPathComponent("DeskGlow/Library", isDirectory: true)
    }()

    override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        configureLayers()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configureLayers()
    }

    private func configureLayers() {
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        imageLayer.contentsGravity = .resizeAspectFill
        imageLayer.masksToBounds = true
        playerLayer.videoGravity = .resizeAspectFill
        playerLayer.isHidden = true
        layer?.addSublayer(imageLayer)
        layer?.addSublayer(playerLayer)
        // 视频由 AVPlayer 自行推进，静态桌面也只在轮换时需要一次回调。
        animationTimeInterval = 30
    }

    override func startAnimation() {
        guard !isAnimating else { return }
        super.startAnimation()
        let folder = libraryURL
        loadTask = Task { [weak self] in
            let files = await Self.libraryItems(in: folder)
            guard !Task.isCancelled, let self else { return }
            self.items = files
            self.nextIndex = 0
            self.loadTask = nil
            self.showNext()
        }
    }

    override func animateOneFrame() {
        if items.count > 1 && loadTask == nil { showNext() }
    }

    override func stopAnimation() {
        super.stopAnimation()
        loadTask?.cancel()
        loadTask = nil
        tearDownVideo()
        displayedURL = nil
        imageLayer.contents = nil
        items.removeAll()
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageLayer.frame = bounds
        playerLayer.frame = bounds
        CATransaction.commit()
    }

    private struct Visibility: Decodable {
        var excludedSources: Set<WallpaperSource>?
    }

    /// 仅使用实际复制到本机图库的文件。跳过仅移除引用的壁纸、隐藏文件及符号链接。
    nonisolated private static func libraryItems(in folder: URL) async -> [URL] {
        let stateURL = folder.deletingLastPathComponent().appendingPathComponent("state.json")
        let hidden = (try? JSONDecoder().decode(Visibility.self, from: Data(contentsOf: stateURL)).excludedSources) ?? []
        let keys: Set<URLResourceKey> = [.isSymbolicLinkKey, .isRegularFileKey]
        guard (try? folder.resourceValues(forKeys: keys).isSymbolicLink) != true,
              let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys),
                  options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        let prefix = folder.standardizedFileURL.path + "/"
        var files: [URL] = []
        while let url = enumerator.nextObject() as? URL {
            guard !Task.isCancelled else { return [] }
            let file = url.standardizedFileURL
            guard WallpaperMedia.kind(for: file) != nil, let info = try? url.resourceValues(forKeys: keys),
                  info.isRegularFile == true, info.isSymbolicLink != true, file.path.hasPrefix(prefix),
                  !hidden.contains(.library(relativePath: String(file.path.dropFirst(prefix.count)))) else { continue }
            files.append(file)
        }
        return files.sorted {
            let order = $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent)
            return order == .orderedSame ? $0.path < $1.path : order == .orderedAscending
        }
    }

    private func showNext() {
        guard !items.isEmpty else { return }
        let files = items
        let start = nextIndex
        let scale = window?.backingScaleFactor ?? 2
        let pixels = min(isPreview ? 1024 : 8192, max(256, Int(ceil(max(bounds.width, bounds.height) * scale))))
        loadTask = Task { [weak self] in
            defer { if !Task.isCancelled { self?.loadTask = nil } }
            // 一次最多尝试一轮，遇到损坏文件立即跳过，切换完成前保留上一帧。
            for offset in files.indices {
                guard !Task.isCancelled else { return }
                let index = (start + offset) % files.count
                let url = files[index]
                if WallpaperMedia.kind(for: url) == .video {
                    let asset = AVURLAsset(url: url)
                    guard (try? await asset.load(.isPlayable)) == true,
                          (try? await asset.loadTracks(withMediaType: .video).isEmpty) == false else { continue }
                    guard !Task.isCancelled, let self else { return }
                    self.showVideo(asset)
                } else {
                    guard let cg = await DesktopImageDecoder.shared.decode(url: url, maxPixel: pixels)?.cgImage else { continue }
                    guard !Task.isCancelled, let self else { return }
                    self.tearDownVideo()
                    self.imageLayer.contents = cg
                }
                self?.displayedURL = url
                self?.nextIndex = (index + 1) % files.count
                return
            }
        }
    }

    private func showVideo(_ asset: AVURLAsset) {
        tearDownVideo()
        let queue = AVQueuePlayer()
        queue.isMuted = true
        looper = AVPlayerLooper(player: queue, templateItem: AVPlayerItem(asset: asset))
        player = queue
        playerLayer.player = queue
        playerLayer.isHidden = false
        imageLayer.contents = nil
        queue.play()
    }

    private func tearDownVideo() {
        playerLayer.isHidden = true
        playerLayer.player = nil
        player?.pause()
        looper?.disableLooping()
        looper = nil
        player?.removeAllItems()
        player = nil
    }
}
