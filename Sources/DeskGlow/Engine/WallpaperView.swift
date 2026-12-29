import AppKit
import AVFoundation
import ImageIO
import QuartzCore

// MARK: - 静态壁纸视图（含互动光晕与鼠标视差）

final class WallpaperView: NSView {
    var parallaxStrength: ParallaxStrength = .standard {
        didSet {
            guard parallaxStrength != oldValue else { return }
            if parallaxEnabled { resetParallax(); updateSublayerFrames(); updatePointer() }
        }
    }

    var glowStrength: GlowStrength = .standard {
        didSet {
            guard glowStrength != oldValue else { return }
            glowLayer.colors = [
                NSColor.white.withAlphaComponent(glowStrength.opacity).cgColor,
                NSColor.white.withAlphaComponent(0.0).cgColor
            ]
            if glowEnabled { updatePointer() }
        }
    }

    var parallaxEnabled = false {
        didSet {
            guard parallaxEnabled != oldValue else { return }
            updateSublayerFrames()
            if !parallaxEnabled {
                resetParallax()
                stopAnimatingIfIdle()
            } else {
                installMouseMonitor()
                updatePointer()
            }
        }
    }

    var glowEnabled = false {
        didSet {
            guard glowEnabled != oldValue else { return }
            glowLayer.isHidden = !glowEnabled
            if !glowEnabled {
                glowLayer.opacity = 0
                stopAnimatingIfIdle()
            } else {
                installMouseMonitor()
                updatePointer()
            }
        }
    }
    /// 填充方式：填充（裁切）/ 适应（留黑边）/ 拉伸铺满
    var fillMode: WallpaperFillMode = .fill {
        didSet {
            guard fillMode != oldValue else { return }
            applyFillMode()
        }
    }

    /// 填充（裁切）模式下的焦点位置
    var fillFocus: FillFocus = .center {
        didSet {
            guard fillFocus != oldValue else { return }
            updateSublayerFrames()
        }
    }

    /// 夜间调暗：在壁纸上叠加一层轻微暗色
    var nightDim: Bool = false {
        didSet {
            dimLayer.isHidden = !nightDim
            dimLayer.opacity = nightDim ? 1 : 0
        }
    }

    /// 动态范围偏好（SDR / 自动 HDR）
    var dynamicRangePreference: DynamicRangePreference = .automatic {
        didSet {
            guard dynamicRangePreference != oldValue else { return }
            refreshStaticContent()
        }
    }

    /// 图像调节：亮度/对比度/饱和度/色温/模糊
    var adjustment: WallpaperAdjustment = .neutral {
        didSet {
            guard adjustment != oldValue else { return }
            applyAdjustment()
        }
    }

    private func applyAdjustment() {
        LayerAdjustments.apply(adjustment, to: imageLayer)
    }

    private let imageLayer = CALayer()
    private let glowLayer = CAGradientLayer()
    private let dimLayer = CALayer()
    private var mouseMonitor: Any?
    private var animationTimer: Timer?
    private var targetOffset: CGPoint = .zero
    private var currentOffset: CGPoint = .zero
    private var targetGlow: CGPoint = .zero
    private var currentGlow: CGPoint = .zero

    private var parallaxInset: CGFloat { parallaxEnabled && fillMode == .fill ? ceil(16 * parallaxStrength.multiplier) : 0 }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.masksToBounds = true
        setupLayers()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        animationTimer?.invalidate()
        if let mouseMonitor {
            NSEvent.removeMonitor(mouseMonitor)
        }
    }

    override var isOpaque: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func setupLayers() {
        imageLayer.contentsGravity = .resizeAspectFill
        imageLayer.masksToBounds = true
        imageLayer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        layer?.addSublayer(imageLayer)

        dimLayer.backgroundColor = NSColor.black.withAlphaComponent(0.22).cgColor
        dimLayer.isHidden = true
        dimLayer.opacity = 0
        layer?.addSublayer(dimLayer)

        glowLayer.type = .radial
        glowLayer.startPoint = CGPoint(x: 0.5, y: 0.5)
        glowLayer.endPoint = CGPoint(x: 1.0, y: 1.0)
        glowLayer.colors = [
            NSColor.white.withAlphaComponent(0.20).cgColor,
            NSColor.white.withAlphaComponent(0.0).cgColor
        ]
        glowLayer.locations = [0, 1]
        glowLayer.opacity = 0
        glowLayer.isHidden = true
        layer?.addSublayer(glowLayer)
        applyAdjustment()
    }

    private func installMouseMonitor() {
        guard mouseMonitor == nil else { return }
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged]
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.updatePointer()
            }
        }
    }

    private func updatePointer() {
        guard parallaxEnabled || glowEnabled else { return }
        guard let window else { return }
        let screenPoint = NSEvent.mouseLocation
        let local = window.convertPoint(fromScreen: screenPoint)
        guard bounds.width > 0, bounds.height > 0 else { return }

        let nx = max(-1, min(1, (local.x / bounds.width) * 2 - 1))
        let ny = max(-1, min(1, (local.y / bounds.height) * 2 - 1))

        if parallaxEnabled {
            let maxOffset: CGFloat = 16 * parallaxStrength.multiplier
            targetOffset = CGPoint(x: -nx * maxOffset, y: -ny * maxOffset)
        }
        if glowEnabled {
            targetGlow = CGPoint(x: nx, y: ny)
        }
        startAnimatingIfNeeded()
    }

    private func startAnimatingIfNeeded() {
        guard animationTimer == nil else { return }
        guard parallaxEnabled || glowEnabled else { return }

        let timer = Timer(
            timeInterval: 1.0 / 60.0,
            target: self,
            selector: #selector(handleAnimationTick),
            userInfo: nil,
            repeats: true
        )
        RunLoop.main.add(timer, forMode: .common)
        animationTimer = timer
        tick()
    }

    @objc private func handleAnimationTick() {
        tick()
    }

    private func stopAnimatingIfIdle() {
        guard !parallaxEnabled, !glowEnabled else { return }
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor); self.mouseMonitor = nil }
        animationTimer?.invalidate()
        animationTimer = nil
        targetOffset = .zero
        currentOffset = .zero
        targetGlow = .zero
        currentGlow = .zero
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageLayer.setAffineTransform(.identity)
        glowLayer.opacity = 0
        CATransaction.commit()
    }

    private func tick() {
        let easing: CGFloat = 0.12
        currentOffset.x += (targetOffset.x - currentOffset.x) * easing
        currentOffset.y += (targetOffset.y - currentOffset.y) * easing
        currentGlow.x += (targetGlow.x - currentGlow.x) * easing
        currentGlow.y += (targetGlow.y - currentGlow.y) * easing

        let offsetSettled = abs(targetOffset.x - currentOffset.x) < 0.05
            && abs(targetOffset.y - currentOffset.y) < 0.05
        let glowSettled = abs(targetGlow.x - currentGlow.x) < 0.002
            && abs(targetGlow.y - currentGlow.y) < 0.002

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if parallaxEnabled && fillMode == .fill {
            imageLayer.setAffineTransform(CGAffineTransform(translationX: currentOffset.x, y: currentOffset.y))
        }
        if glowEnabled {
            let centerX = 0.5 + currentGlow.x * 0.38
            let centerY = 0.5 + currentGlow.y * 0.38
            let radius = max(bounds.width, bounds.height) * 0.55
            glowLayer.bounds = CGRect(x: 0, y: 0, width: radius * 2, height: radius * 2)
            glowLayer.position = CGPoint(x: bounds.width * centerX, y: bounds.height * centerY)
            glowLayer.opacity = 1
        }
        CATransaction.commit()

        if offsetSettled && glowSettled {
            animationTimer?.invalidate()
            animationTimer = nil
        }
    }

    private func resetParallax() {
        targetOffset = .zero
        currentOffset = .zero
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageLayer.setAffineTransform(.identity)
        CATransaction.commit()
    }

    override func layout() {
        super.layout()
        updateSublayerFrames()
        if glowEnabled {
            let radius = max(bounds.width, bounds.height) * 0.55
            glowLayer.bounds = CGRect(x: 0, y: 0, width: radius * 2, height: radius * 2)
            glowLayer.position = CGPoint(
                x: bounds.width * (0.5 + currentGlow.x * 0.38),
                y: bounds.height * (0.5 + currentGlow.y * 0.38)
            )
        }
    }

    private func applyFillMode() {
        resetParallax()
        switch fillMode {
        case .fill:
            imageLayer.contentsGravity = .resizeAspectFill
        case .fit:
            imageLayer.contentsGravity = .resizeAspect
        case .stretch:
            imageLayer.contentsGravity = .resize
        }
        updateSublayerFrames()
        if parallaxEnabled { updatePointer() }
    }

    /// 在四个焦点方向上也保留足够的移动余量。未启用视差时不额外放大。
    static func fillFrame(in bounds: CGRect, image: CGSize, focus: FillFocus, inset: CGFloat) -> CGRect {
        let canvas = bounds.insetBy(dx: -inset, dy: -inset)
        guard image.width > 0, image.height > 0 else { return canvas }
        let scale = max(canvas.width / image.width, canvas.height / image.height)
        let width = max(canvas.width, image.width * scale)
        let height = max(canvas.height, image.height * scale)
        return CGRect(x: canvas.minX - (width - canvas.width) * (1 + focus.offset.x) / 2,
                      y: canvas.minY - (height - canvas.height) * (1 - focus.offset.y) / 2,
                      width: width, height: height)
    }

    private func updateSublayerFrames() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dimLayer.frame = bounds
        switch fillMode {
        case .fill:
            let rect = Self.fillFrame(in: bounds, image: currentImage?.size ?? .zero, focus: fillFocus, inset: parallaxInset)
            imageLayer.bounds = CGRect(origin: .zero, size: rect.size)
            imageLayer.position = CGPoint(x: rect.midX, y: rect.midY)
        case .fit, .stretch:
            imageLayer.bounds = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height)
            imageLayer.position = CGPoint(x: bounds.width / 2, y: bounds.height / 2)
        }
        CATransaction.commit()
    }

    // MARK: - 内容

    private var currentImage: NSImage?
    private var currentCGImage: CGImage?

    private func refreshStaticContent() {
        guard let cgImage = currentCGImage, window != nil else { return }
        ColorSpaceRenderer.apply(to: imageLayer, cgImage: cgImage, preference: dynamicRangePreference, screen: window?.screen)
    }

    func setImage(_ image: NSImage) {
        let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        setContent(image: image, cgImage: cg)
    }

    func setContent(image: NSImage, cgImage: CGImage?) {
        let hadContent = imageLayer.contents != nil
        currentImage = image
        currentCGImage = cgImage
        if let cgImage {
            ColorSpaceRenderer.apply(to: imageLayer, cgImage: cgImage, preference: dynamicRangePreference, screen: window?.screen)
        } else {
            imageLayer.contents = image
        }
        updateSublayerFrames()
        if hadContent && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            // 切换壁纸时做一次淡入过渡，避免画面生硬跳变
            let transition = CATransition()
            transition.type = .fade
            transition.duration = 0.28
            transition.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            imageLayer.add(transition, forKey: "wallpaperSwitch")
        }
        if parallaxEnabled || glowEnabled {
            updatePointer()
        }
    }

    func clear() {
        parallaxEnabled = false
        glowEnabled = false
        currentImage = nil
        currentCGImage = nil
        imageLayer.contents = nil
        resetParallax()
    }
}

// MARK: - 跨屏延展

final class SpanView: NSView {
    private let cropLayer = CALayer()
    private let imageLayer = CALayer()
    private let dimLayer = CALayer()
    private var canvasSize: CGSize = .zero
    private var cropOrigin: CGPoint = .zero
    private var mediaSize: CGSize = .zero

    var nightDim: Bool = false {
        didSet {
            dimLayer.isHidden = !nightDim
            dimLayer.opacity = nightDim ? 1 : 0
        }
    }

    private var currentCGImage: CGImage?

    var dynamicRangePreference: DynamicRangePreference = .automatic {
        didSet {
            guard dynamicRangePreference != oldValue else { return }
            if let currentCGImage, window != nil {
                ColorSpaceRenderer.apply(to: imageLayer, cgImage: currentCGImage, preference: dynamicRangePreference, screen: window?.screen)
            }
        }
    }

    /// 图像调节：亮度/对比度/饱和度/色温/模糊
    var adjustment: WallpaperAdjustment = .neutral {
        didSet {
            guard adjustment != oldValue else { return }
            LayerAdjustments.apply(adjustment, to: imageLayer)
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.masksToBounds = true

        cropLayer.masksToBounds = true
        layer?.addSublayer(cropLayer)

        imageLayer.contentsGravity = .resize
        imageLayer.masksToBounds = true
        cropLayer.addSublayer(imageLayer)

        dimLayer.backgroundColor = NSColor.black.withAlphaComponent(0.22).cgColor
        dimLayer.isHidden = true
        dimLayer.opacity = 0
        layer?.addSublayer(dimLayer)
        LayerAdjustments.apply(adjustment, to: imageLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isOpaque: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func configure(canvasSize: CGSize, cropOrigin: CGPoint, mediaSize: CGSize, image: NSImage, cgImage: CGImage? = nil) {
        self.canvasSize = canvasSize
        self.cropOrigin = cropOrigin
        self.mediaSize = mediaSize
        let resolvedCG = cgImage ?? image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        self.currentCGImage = resolvedCG
        if let resolvedCG {
            ColorSpaceRenderer.apply(to: imageLayer, cgImage: resolvedCG, preference: dynamicRangePreference, screen: window?.screen)
        } else {
            imageLayer.contents = image
        }
        needsLayout = true
        layoutSubtreeIfNeeded()
    }

    override func layout() {
        super.layout()
        guard canvasSize.width > 0, canvasSize.height > 0, mediaSize.width > 0, mediaSize.height > 0 else {
            return
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cropLayer.frame = bounds
        dimLayer.frame = bounds

        let scale = max(canvasSize.width / mediaSize.width, canvasSize.height / mediaSize.height)
        let scaledWidth = mediaSize.width * scale
        let scaledHeight = mediaSize.height * scale
        let offsetX = (canvasSize.width - scaledWidth) / 2
        let offsetY = (canvasSize.height - scaledHeight) / 2

        imageLayer.bounds = CGRect(x: 0, y: 0, width: scaledWidth, height: scaledHeight)
        imageLayer.position = CGPoint(
            x: offsetX - cropOrigin.x + scaledWidth / 2,
            y: offsetY - cropOrigin.y + scaledHeight / 2
        )
        CATransaction.commit()
    }
}


// MARK: - 拼贴视图（2×2 网格）

final class CollageView: NSView {
    private var layers: [CALayer] = []
    private var wallpapers: [Wallpaper] = []
    private var loadToken = 0
    private var loadTask: Task<Void, Never>?
    private let dimLayer = CALayer()
    var nightDim = false {
        didSet { dimLayer.isHidden = !nightDim }
    }
    private var cgImages: [CGImage?] = [nil, nil, nil, nil]

    var dynamicRangePreference: DynamicRangePreference = .automatic {
        didSet {
            guard dynamicRangePreference != oldValue else { return }
            applyCollageColors()
        }
    }

    /// 图像调节：亮度/对比度/饱和度/色温/模糊
    var adjustment: WallpaperAdjustment = .neutral {
        didSet {
            guard adjustment != oldValue else { return }
            LayerAdjustments.apply(adjustment, to: layers)
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.masksToBounds = true
        for _ in 0..<4 {
            let cell = CALayer()
            cell.contentsGravity = .resizeAspectFill
            cell.masksToBounds = true
            cell.backgroundColor = NSColor.black.cgColor
            layer?.addSublayer(cell)
            layers.append(cell)
        }
        dimLayer.backgroundColor = NSColor.black.withAlphaComponent(0.22).cgColor
        dimLayer.isHidden = true
        layer?.addSublayer(dimLayer)
        LayerAdjustments.apply(adjustment, to: layers)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isOpaque: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// 拼贴中某张壁纸加载失败时回调（文件缺失、损坏、超大等）。
    var onLoadFailure: ((Wallpaper, ImageLoader.LoadFailure) -> Void)?

    func cancelLoading() {
        loadTask?.cancel()
        loadTask = nil
        loadToken += 1
    }

    func setWallpapers(_ items: [Wallpaper], maxPixel: Int) {
        cancelLoading()
        wallpapers = items
        let token = loadToken
        let slice = Array(items.prefix(4))
        loadTask = Task.detached(priority: .userInitiated) { [weak self] in
            let outcome = CollageView.loadSlice(slice, maxPixel: maxPixel)
            await MainActor.run { [weak self] in
                guard let self, self.loadToken == token else { return }
                self.cgImages = outcome.cgImages
                self.applyCollageColors()
                for entry in outcome.failures {
                    self.onLoadFailure?(entry.wallpaper, entry.failure)
                }
            }
        }
    }

    /// 拼贴加载结果：图片与失败条目分离，避免在并发闭包中捕获可变数组。
    private struct LoadOutcome: Sendable {
        var cgImages: [CGImage?]
        var failures: [FailureEntry]
    }

    private func applyCollageColors() {
        let screen = window?.screen
        for (index, layer) in layers.enumerated() {
            guard let cg = index < cgImages.count ? cgImages[index] : nil else { layer.contents = nil; continue }
            ColorSpaceRenderer.apply(to: layer, cgImage: cg, preference: dynamicRangePreference, screen: screen)
        }
        // 重新确保滤镜在 contents 替换后仍然生效
        LayerAdjustments.apply(adjustment, to: layers)
    }

    private struct FailureEntry: Sendable {
        let wallpaper: Wallpaper
        let failure: ImageLoader.LoadFailure
    }

    nonisolated private static func loadSlice(_ slice: [Wallpaper], maxPixel: Int) -> LoadOutcome {
        var cgImages: [CGImage?] = []
        var failures: [FailureEntry] = []
        var images: [UUID: CGImage] = [:]
        for item in slice {
            if Task.isCancelled { break }
            if let prior = images[item.id] { cgImages.append(prior); continue }
            if item.kind == .image {
                let result = ImageLoader.loadResult(url: item.url, maxPixel: maxPixel)
                cgImages.append(result.cgImage ?? result.image?.cgImage(forProposedRect: nil, context: nil, hints: nil))
                if let failure = result.failure {
                    failures.append(FailureEntry(wallpaper: item, failure: failure))
                }
            } else {
                let frame = ThumbnailProvider.videoFrameSync(url: item.url, maxPixel: maxPixel)
                cgImages.append(frame)
                if frame == nil { failures.append(FailureEntry(wallpaper: item, failure: .unreadable)) }
            }
            images[item.id] = cgImages.last ?? nil
        }
        return LoadOutcome(cgImages: cgImages, failures: failures)
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dimLayer.frame = bounds
        let halfW = bounds.width / 2
        let halfH = bounds.height / 2
        let rects = [
            CGRect(x: 0, y: halfH, width: halfW, height: halfH),
            CGRect(x: halfW, y: halfH, width: halfW, height: halfH),
            CGRect(x: 0, y: 0, width: halfW, height: halfH),
            CGRect(x: halfW, y: 0, width: halfW, height: halfH)
        ]
        for (index, cell) in layers.enumerated() where index < rects.count {
            cell.frame = rects[index]
        }
        CATransaction.commit()
    }
}
