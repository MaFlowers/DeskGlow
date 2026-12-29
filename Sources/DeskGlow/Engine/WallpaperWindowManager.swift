import AppKit
import AVFoundation

/// 单块屏幕上的壁纸窗口与视图。
@MainActor
final class ScreenSlot {
    let screenID: String
    var window: DesktopWindow?
    var kind: RenderKind = .none
    var renderKey: String = ""
    var pendingKey: String?
    var pendingLoad: Task<Void, Never>?

    func cancelPendingLoad() {
        pendingLoad?.cancel()
        pendingLoad = nil
        pendingKey = nil
    }
    var wallpaper: Wallpaper?
    var wallpaperView: WallpaperView?
    var videoView: VideoLoopView?
    var spanView: SpanView?
    var collageView: CollageView?

    init(screenID: String) {
        self.screenID = screenID
    }

    enum RenderKind {
        case none
        case image
        case video
        case span
    }

    var isDynamic: Bool {
        kind == .video
    }

    func setPaused(_ paused: Bool) {
        videoView?.setPlayback(!paused)
    }

    func setAdjustment(_ adjustment: WallpaperAdjustment) {
        wallpaperView?.adjustment = adjustment
        videoView?.adjustment = adjustment
        spanView?.adjustment = adjustment
        collageView?.adjustment = adjustment
    }

    func setInteractive(
        parallax: Bool,
        glow: Bool,
        parallaxStrength: ParallaxStrength = .standard,
        glowStrength: GlowStrength = .standard
    ) {
        wallpaperView?.parallaxEnabled = parallax
        wallpaperView?.glowEnabled = glow
        wallpaperView?.parallaxStrength = parallaxStrength
        wallpaperView?.glowStrength = glowStrength
    }

    func teardown() {
        cancelPendingLoad()
        wallpaperView?.clear()
        collageView?.cancelLoading()
        videoView?.unload()
        videoView = nil
        wallpaperView = nil
        spanView = nil
        collageView = nil
        window?.orderOut(nil)
        window?.contentView = nil
        window = nil
        kind = .none
        renderKey = ""
        wallpaper = nil
    }
}

/// 管理所有显示器上的桌面壁纸窗口。
@MainActor
final class WallpaperWindowManager {
    struct Plan {
        /// 每块屏幕独立显示时的壁纸（键为显示器 ID）。
        var perScreen: [String: Wallpaper] = [:]
        /// 跨屏延展模式下使用的壁纸。
        var spanWallpaper: Wallpaper?
        /// 生成计划时使用的展示模式：只有 mirror 模式才允许「单元素 perScreen 应用到所有屏幕」的兜底。
        var mode: DisplayMode = .mirror
        var parallax: Bool = false
        var glow: Bool = false
        var parallaxStrength: ParallaxStrength = .standard
        var glowStrength: GlowStrength = .standard
        var playbackRate: Double = 1.0
        var fillMode: WallpaperFillMode = .fill
        var fillFocus: FillFocus = .center
        var nightDim: Bool = false
        var dynamicRangePreference: DynamicRangePreference = .automatic
        /// 图像调节参数
        var adjustment: WallpaperAdjustment = .neutral
        /// 保留元数据以区分同名、同路径原地替换的视频。
        var videoPlaylist: [Wallpaper] = []
        var overlayDisplayIDs: Set<String> = []
        func videoQueue(startingAt item: Wallpaper) -> [Wallpaper] {
            guard videoPlaylist.count > 1, let index = videoPlaylist.firstIndex(where: { $0.id == item.id }) else {
                return [item]
            }
            return Array(videoPlaylist[index...] + videoPlaylist[..<index])
        }
        /// 视频循环区间（秒）
        var videoLoopStart: Double?
        var videoLoopEnd: Double?
        var videoLoopTransitionEnabled: Bool = true
        var videoLoopTransitionDuration: Double = VideoLoopTransitionPlan.defaultDuration
        var videoAudioEnabled: Bool = false
        var videoVolume: Double = 0.5
        /// 拼贴模式：最多 4 张壁纸按 2×2 网格铺满屏幕（空表示不启用）
        var collageWallpapers: [Wallpaper] = []
    }

    private(set) var slots: [String: ScreenSlot] = [:]
    private let displaysWindows: Bool
    private var audioScreenID: String?

    init(displaysWindows: Bool = true) {
        self.displaysWindows = displaysWindows
    }
    private(set) var plan = Plan()
    private(set) var isPaused = false

    /// 壁纸加载失败回调（文件缺失、损坏、超大等），由 AppState 转成提示。
    var onLoadFailure: ((Wallpaper, ImageLoader.LoadFailure) -> Void)?
    /// 已报告过失败的壁纸 ID，避免同一次计划重复提示。
    private var reportedFailures: Set<UUID> = []
    var onLoadSuccess: ((UUID) -> Void)?
    var onPlaylistAdvance: ((String, UUID) -> Void)?

    /// 每块屏实际播放的片段与用户选择的列表起点分开保存。
    var playingVideoIDs: [String: UUID] {
        guard !plan.videoPlaylist.isEmpty, plan.collageWallpapers.isEmpty else { return [:] }
        var result: [String: UUID] = [:]
        for (id, slot) in slots where !plan.overlayDisplayIDs.contains(id) && plan.perScreen[id]?.kind == .video {
            guard let view = slot.videoView, let url = view.playingURL,
                  let current = plan.videoPlaylist.first(where: { $0.url == url }) else { continue }
            result[id] = current.id
        }
        return result
    }

    // MARK: - 应用计划

    func apply(_ newPlan: Plan, paused: Bool) {
        plan = newPlan
        isPaused = paused

        let screens = NSScreen.screens
        let liveIDs = Set(screens.map { DisplayInfo.screenID(for: $0) })

        for (id, slot) in slots where !liveIDs.contains(id) {
            slot.teardown()
            slots.removeValue(forKey: id)
        }

        let canvas = canvasRect(for: screens)
        let scale = screens.map(\.backingScaleFactor).max() ?? 1
        audioScreenID = screens.lazy.map { DisplayInfo.screenID(for: $0) }.first {
            (newPlan.collageWallpapers.isEmpty || newPlan.overlayDisplayIDs.contains($0)) &&
                newPlan.perScreen[$0]?.kind == .video
        }
        for screen in screens {
            let id = DisplayInfo.screenID(for: screen)
            let slot = slotFor(id)
            if newPlan.overlayDisplayIDs.contains(id) {
                applySingle(wallpaper: newPlan.perScreen[id], to: slot, screen: screen)
            } else if !newPlan.collageWallpapers.isEmpty {
                applyCollage(wallpapers: newPlan.collageWallpapers, to: slot, screen: screen)
            } else if let span = newPlan.spanWallpaper, span.kind == .image, screens.count > 1 {
                applyImage(span, to: slot, screen: screen, spanCanvas: canvas, scale: scale)
            } else {
                let mirror = newPlan.perScreen.count == 1 && newPlan.mode == .mirror && newPlan.overlayDisplayIDs.isEmpty
                applySingle(wallpaper: mirror ? newPlan.perScreen.first?.value : newPlan.perScreen[id], to: slot, screen: screen)
            }
        }
    }

    func setPaused(_ paused: Bool) {
        isPaused = paused
        for slot in slots.values {
            slot.setPaused(paused)
        }
    }

    func setInteractive(
        parallax: Bool,
        glow: Bool,
        parallaxStrength: ParallaxStrength = .standard,
        glowStrength: GlowStrength = .standard
    ) {
        plan.parallax = parallax
        plan.glow = glow
        plan.parallaxStrength = parallaxStrength
        plan.glowStrength = glowStrength
        for slot in slots.values {
            slot.setInteractive(
                parallax: parallax && !isPaused,
                glow: glow && !isPaused,
                parallaxStrength: parallaxStrength,
                glowStrength: glowStrength
            )
        }
    }

    func setAdjustment(_ adjustment: WallpaperAdjustment) {
        plan.adjustment = adjustment
        for slot in slots.values {
            slot.setAdjustment(adjustment)
        }
    }

    func setPlaybackRate(_ rate: Double) {
        plan.playbackRate = rate
        for slot in slots.values {
            slot.videoView?.setRate(Float(rate))
        }
    }

    func clearAll() {
        for slot in slots.values {
            slot.teardown()
        }
        slots.removeAll()
        plan = Plan()
    }

    // MARK: - 单屏渲染

    private func slotFor(_ id: String) -> ScreenSlot {
        if let existing = slots[id] {
            return existing
        }
        let slot = ScreenSlot(screenID: id)
        slots[id] = slot
        return slot
    }

    private func ensureWindow(for slot: ScreenSlot, screen: NSScreen, contentView: NSView) {
        guard displaysWindows else { return }
        if let window = slot.window {
            if window.contentView !== contentView {
                window.contentView = contentView
            }
            window.attach(to: screen)
        } else {
            slot.window = DesktopWindow(screen: screen, contentView: contentView)
        }
    }

    private func applySingle(wallpaper: Wallpaper?, to slot: ScreenSlot, screen: NSScreen) {
        guard let wallpaper else { slot.teardown(); return }
        if wallpaper.kind == .image {
            applyImage(wallpaper, to: slot, screen: screen, spanCanvas: nil, scale: screen.backingScaleFactor)
            return
        }
        slot.cancelPendingLoad()
        let queue = plan.overlayDisplayIDs.contains(slot.screenID) ? [wallpaper] : plan.videoQueue(startingAt: wallpaper)
        let key = "video|" + queue.map(\.renderKey).joined(separator: "\n")
        if slot.renderKey == key, let view = slot.videoView {
            slot.wallpaper = wallpaper
            slot.window?.attach(to: screen)
            configureVideo(view, slot: slot)
            return
        }
        let view = VideoLoopView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.autoresizingMask = [.width, .height]
        if queue.count > 1 {
            let ids = Dictionary(queue.map { ($0.url, $0.id) }, uniquingKeysWith: { first, _ in first })
            view.onPlaylistAdvance = { [weak self, weak slot, weak view] url in
                guard let self, let slot, slot.renderKey == key, slot.videoView === view,
                      slot.pendingLoad == nil, let id = ids[url] else { return }
                self.onPlaylistAdvance?(slot.screenID, id)
            }
        }
        view.onLoadFailure = { [weak self, weak slot] url in
            guard let self, let slot, slot.renderKey == key,
                  let item = queue.first(where: { $0.url == url }) else { return }
            self.reportFailure(item, .unreadable)
        }
        slot.wallpaperView?.clear()
        slot.wallpaperView = nil
        slot.collageView?.cancelLoading()
        slot.collageView = nil
        slot.spanView = nil
        slot.videoView?.unload()
        slot.videoView = view
        slot.kind = .video
        slot.renderKey = key
        slot.wallpaper = wallpaper
        configureVideo(view, slot: slot)
        ensureWindow(for: slot, screen: screen, contentView: view)
        view.loadPlaylist(urls: queue.map(\.url))
    }

    private func configureVideo(_ view: VideoLoopView, slot: ScreenSlot) {
        view.setRate(Float(plan.playbackRate))
        view.setAudio(enabled: plan.videoAudioEnabled && slot.screenID == audioScreenID, volume: Float(plan.videoVolume))
        view.setLoopConfiguration(start: plan.videoLoopStart, end: plan.videoLoopEnd,
                                  transitionEnabled: plan.videoLoopTransitionEnabled,
                                  transitionDuration: plan.videoLoopTransitionDuration)
        view.fillMode = plan.fillMode
        view.nightDim = plan.nightDim
        view.dynamicRangePreference = plan.dynamicRangePreference
        view.adjustment = plan.adjustment
        view.setPlayback(!isPaused)
    }

    // MARK: - 单图和跨屏共用异步解码

    private func applyImage(_ wallpaper: Wallpaper, to slot: ScreenSlot, screen: NSScreen,
                            spanCanvas: CGRect?, scale: CGFloat) {
        let area = spanCanvas ?? screen.frame
        guard area.width > 0, area.height > 0 else { slot.teardown(); return }
        let pixel = Int(ceil(max(area.width, area.height) * scale))
        let layout = spanCanvas == nil ? "image" : "span|\(area)|\(screen.frame)"
        let key = "\(layout)|\(wallpaper.renderKey)|\(pixel)"
        if key == slot.pendingKey { return }
        slot.cancelPendingLoad()
        if slot.renderKey == key {
            slot.wallpaper = wallpaper
            slot.window?.attach(to: screen)
            configureImage(slot)
            return
        }

        // 保留旧画面直到新图可用，切换过程中立即停止旧视频音频。
        slot.videoView?.setPlayback(false)
        slot.pendingKey = key
        slot.pendingLoad = Task(priority: .userInitiated) { [weak self, weak slot] in
            guard let result = await DesktopImageDecoder.shared.decode(url: wallpaper.url, maxPixel: pixel),
                  !Task.isCancelled, let self, let slot, slot.pendingKey == key else { return }
            slot.pendingKey = nil
            slot.pendingLoad = nil
            guard let image = result.image else {
                self.reportFailure(wallpaper, result.failure ?? .unreadable)
                slot.teardown()
                return
            }
            if self.reportedFailures.remove(wallpaper.id) != nil { self.onLoadSuccess?(wallpaper.id) }
            slot.videoView?.unload()
            slot.videoView = nil
            slot.collageView?.cancelLoading()
            slot.collageView = nil
            slot.wallpaper = wallpaper
            slot.renderKey = key
            let frame = NSRect(origin: .zero, size: screen.frame.size)
            if let canvas = spanCanvas {
                let view = slot.spanView ?? SpanView(frame: frame)
                view.autoresizingMask = [.width, .height]
                slot.wallpaperView?.clear()
                slot.wallpaperView = nil
                slot.spanView = view
                slot.kind = .span
                self.ensureWindow(for: slot, screen: screen, contentView: view)
                self.configureImage(slot)
                view.configure(canvasSize: canvas.size,
                               cropOrigin: CGPoint(x: screen.frame.minX - canvas.minX, y: screen.frame.minY - canvas.minY),
                               mediaSize: image.size, image: image, cgImage: result.cgImage)
            } else {
                let view = slot.wallpaperView ?? WallpaperView(frame: frame)
                view.autoresizingMask = [.width, .height]
                slot.spanView = nil
                slot.wallpaperView = view
                slot.kind = .image
                self.ensureWindow(for: slot, screen: screen, contentView: view)
                self.configureImage(slot)
                view.setContent(image: image, cgImage: result.cgImage)
            }
        }
    }

    private func configureImage(_ slot: ScreenSlot) {
        slot.setInteractive(parallax: plan.parallax && !isPaused, glow: plan.glow && !isPaused,
                            parallaxStrength: plan.parallaxStrength, glowStrength: plan.glowStrength)
        slot.wallpaperView?.fillMode = plan.fillMode
        slot.wallpaperView?.fillFocus = plan.fillFocus
        slot.wallpaperView?.nightDim = plan.nightDim
        slot.wallpaperView?.dynamicRangePreference = plan.dynamicRangePreference
        slot.spanView?.nightDim = plan.nightDim
        slot.spanView?.dynamicRangePreference = plan.dynamicRangePreference
        slot.setAdjustment(plan.adjustment)
    }

    // MARK: - 拼贴渲染

    private func applyCollage(wallpapers: [Wallpaper], to slot: ScreenSlot, screen: NSScreen) {
        slot.cancelPendingLoad()
        let signature = wallpapers.map(\.renderKey).joined(separator: "\n")
        let pixel = maxPixelSize(for: screen) / 2
        let key = "collage|\(signature)|\(pixel)"
        let reload = slot.renderKey != key
        let view = slot.collageView ?? CollageView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.autoresizingMask = [.width, .height]
        view.adjustment = plan.adjustment
        view.dynamicRangePreference = plan.dynamicRangePreference
        view.nightDim = plan.nightDim
        view.onLoadFailure = { [weak self] item, failure in self?.reportFailure(item, failure) }
        slot.wallpaperView?.clear()
        slot.wallpaperView = nil
        slot.videoView?.unload()
        slot.videoView = nil
        slot.spanView = nil
        slot.collageView = view
        slot.kind = .image
        slot.renderKey = key
        slot.wallpaper = wallpapers.first
        ensureWindow(for: slot, screen: screen, contentView: view)
        if reload { view.setWallpapers(wallpapers, maxPixel: pixel) }
    }

    private func canvasRect(for screens: [NSScreen]) -> CGRect {
        var result = CGRect.null
        for screen in screens {
            result = result.union(screen.frame)
        }
        return result.isNull ? .zero : result
    }

    private func maxPixelSize(for screen: NSScreen) -> Int {
        let scale = screen.backingScaleFactor
        return Int(max(screen.frame.width, screen.frame.height) * scale)
    }

    // MARK: - 加载失败上报

    private func reportFailure(_ wallpaper: Wallpaper, _ failure: ImageLoader.LoadFailure) {
        guard !reportedFailures.contains(wallpaper.id) else { return }
        reportedFailures.insert(wallpaper.id)
        onLoadFailure?(wallpaper, failure)
    }

    /// 清除失败记录（壁纸文件被修复或重新导入后调用，允许再次上报）。
    func resetFailureReports() {
        reportedFailures.removeAll()
    }
}
