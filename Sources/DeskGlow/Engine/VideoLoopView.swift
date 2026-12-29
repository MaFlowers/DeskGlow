import AppKit
import AVFoundation
import QuartzCore

// MARK: - 视频壁纸视图（AVPlayerLooper 无缝循环）

final class VideoLoopView: NSView {
    private let layerA = AVPlayerLayer()
    private let layerB = AVPlayerLayer()
    private let dimLayer = CALayer()
    private var metadataTask: Task<Void, Never>?
    private var failedURLs = Set<URL>()
    private var statusObservation: NSKeyValueObservation?
    private var pendingPlaylistIndex: Int?
    var onLoadFailure: ((URL) -> Void)?
    var onPlaylistAdvance: ((URL) -> Void)?
    private var reportedURL: URL?
    var playingURL: URL? { currentSourceURL() }
    var currentSeconds: Double { activePlayer?.currentTime().seconds ?? 0 }
    var playingRate: Float { activePlayer?.rate ?? 0 }

    var fillMode: WallpaperFillMode = .fill {
        didSet {
            guard oldValue != fillMode else { return }
            let gravity: AVLayerVideoGravity
            switch fillMode {
            case .fill: gravity = .resizeAspectFill
            case .fit: gravity = .resizeAspect
            case .stretch: gravity = .resize
            }
            layerA.videoGravity = gravity
            layerB.videoGravity = gravity
        }
    }
    var nightDim = false {
        didSet { dimLayer.isHidden = !nightDim }
    }
    private var playerA: AVQueuePlayer?
    private var playerB: AVQueuePlayer?
    private var activeIsA = true
    private var looper: AVPlayerLooper?
    private var sourceURL: URL?
    private var assetDuration: Double = 0

    private var shouldPlay = false
    private var playbackRate: Float = 1.0
    private var playlistURLs: [URL] = []
    private var playlistIndex = 0
    private var playlistObserver: NSObjectProtocol?
    private var loopStart: Double?
    private var loopEnd: Double?
    private var timeObserver: Any?
    private var audioEnabled = false
    private var volume: Float = 0.5

    private var loopTransition = VideoLoopTransitionPlan(enabled: true, duration: VideoLoopTransitionPlan.defaultDuration)
    private var isCrossfading = false
    private var crossfadeTimer: Timer?
    private var crossfadeBeganAt: TimeInterval = 0
    private var crossfadeRequestedAt: TimeInterval = 0
    private var crossfadeWallDuration: Double = 0.8
    private var crossfadeOutPlayer: AVQueuePlayer?
    private var crossfadeInPlayer: AVQueuePlayer?

    var dynamicRangePreference: DynamicRangePreference = .automatic {
        didSet {
            guard dynamicRangePreference != oldValue else { return }
            applyVideoDynamicRange()
        }
    }
    private var videoHasHDR: Bool?

    /// 图像调节：亮度/对比度/饱和度/色温/模糊
    var adjustment: WallpaperAdjustment = .neutral {
        didSet {
            guard adjustment != oldValue else { return }
            LayerAdjustments.apply(adjustment, to: layerA)
            LayerAdjustments.apply(adjustment, to: layerB)
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.masksToBounds = true
        for playerLayer in [layerA, layerB] {
            playerLayer.videoGravity = .resizeAspectFill
            playerLayer.backgroundColor = NSColor.black.cgColor
            playerLayer.needsDisplayOnBoundsChange = true
            LayerAdjustments.apply(adjustment, to: playerLayer)
            layer?.addSublayer(playerLayer)
        }
        dimLayer.backgroundColor = NSColor.black.withAlphaComponent(0.22).cgColor
        dimLayer.isHidden = true
        layer?.addSublayer(dimLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isOpaque: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    deinit {
        metadataTask?.cancel()
        if let timeObserver {
            (activeIsA ? playerA : playerB)?.removeTimeObserver(timeObserver)
        }
        crossfadeTimer?.invalidate()
        if let playlistObserver {
            NotificationCenter.default.removeObserver(playlistObserver)
        }
    }

    private var activePlayer: AVQueuePlayer? {
        activeIsA ? playerA : playerB
    }

    private var activeLayer: AVPlayerLayer {
        activeIsA ? layerA : layerB
    }

    private var inactiveLayer: AVPlayerLayer {
        activeIsA ? layerB : layerA
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layerA.frame = bounds
        layerB.frame = bounds
        dimLayer.frame = bounds
        CATransaction.commit()
    }

    func load(url: URL) {
        failedURLs.removeAll()
        playlistIndex = 0
        playlistURLs = []
        sourceURL = url
        rebuildPlayback()
    }

    /// 依次播放多个视频（循环轮播整个列表）：一个视频播完平滑叠化到下一个。
    func loadPlaylist(urls: [URL]) {
        guard !urls.isEmpty else {
            unload()
            return
        }
        if urls.count <= 1 {
            load(url: urls[0])
            return
        }
        failedURLs.removeAll()
        sourceURL = nil
        playlistURLs = urls
        playlistIndex = 0
        rebuildPlayback()
    }

    /// 一次性设置循环区间与淡入淡出参数（仅在配置变化时重建一次播放器）。
    func setLoopConfiguration(
        start: Double?,
        end: Double?,
        transitionEnabled: Bool,
        transitionDuration: Double
    ) {
        let nextTransition = VideoLoopTransitionPlan(enabled: transitionEnabled, duration: transitionDuration)
        let nextStart = start
        let nextEnd = end
        if loopStart == nextStart, loopEnd == nextEnd, loopTransition.enabled == nextTransition.enabled {
            // 调整过渡时长只影响下次叠化，无需从头播放。
            loopTransition = nextTransition
            return
        }
        loopStart = nextStart
        loopEnd = nextEnd
        loopTransition = nextTransition
        if sourceURL != nil || !playlistURLs.isEmpty {
            rebuildPlayback()
        }
    }

    /// 设置音频（默认静音）。
    func setAudio(enabled: Bool, volume: Float) {
        audioEnabled = enabled
        self.volume = max(0, min(1, volume))
        activePlayer?.isMuted = !enabled
        if isCrossfading {
            crossfadeInPlayer?.isMuted = !enabled
        } else {
            activePlayer?.volume = self.volume
        }
    }

    // MARK: - 播放引擎

    private var hasCustomLoopRange: Bool {
        if let end = loopEnd, end > max(0, loopStart ?? 0) { return true }
        return false
    }

    private func rebuildPlayback() {
        teardownPlayers()
        assetDuration = 0

        // 未开启淡入淡出且整段循环单视频：保留 AVPlayerLooper 低开销无缝循环
        if playlistURLs.count <= 1, let url = sourceURL, !loopTransition.enabled, !hasCustomLoopRange {
            let item = makeItem(url: url)
            let queuePlayer = AVQueuePlayer()
            configure(player: queuePlayer, actionAtEnd: .advance)
            playerA = queuePlayer
            activeIsA = true
            layerA.player = queuePlayer
            looper = AVPlayerLooper(player: queuePlayer, templateItem: item)
            loadDuration(for: url)
            startPlaybackIfNeeded(queuePlayer)
            return
        }

        // 其余情况统一使用单播放器 + 高频时间监听（支持交叉淡化、自定义区间和播放列表）
        guard let url = currentSourceURL() else { return }
        let queuePlayer = AVQueuePlayer(playerItem: makeItem(url: url))
        configure(player: queuePlayer, actionAtEnd: .none)
        playerA = queuePlayer
        activeIsA = true
        layerA.player = queuePlayer
        layerA.opacity = 1
        layerB.opacity = 0
        loadDuration(for: url)
        if hasCustomLoopRange, let start = loopStart, start > 0 {
            queuePlayer.seek(to: CMTime(seconds: start, preferredTimescale: 600),
                             toleranceBefore: .zero, toleranceAfter: .zero)
        }
        startPlaybackIfNeeded(queuePlayer)
        installTimeObserver(on: queuePlayer)
        installItemEndObserver(on: queuePlayer)
    }

    private func makeItem(url: URL) -> AVPlayerItem {
        let item = AVPlayerItem(asset: AVURLAsset(url: url))
        item.preferredForwardBufferDuration = 2
        return item
    }

    private func configure(player: AVQueuePlayer, actionAtEnd: AVPlayer.ActionAtItemEnd) {
        player.automaticallyWaitsToMinimizeStalling = false
        player.isMuted = !audioEnabled
        player.volume = volume
        player.actionAtItemEnd = actionAtEnd
    }

    private func startPlaybackIfNeeded(_ player: AVQueuePlayer) {
        guard shouldPlay else { return }
        player.playImmediately(atRate: playbackRate)
    }

    private func loadDuration(for url: URL) {
        if reportedURL != url {
            let previous = reportedURL
            reportedURL = url
            if previous != nil && playlistURLs.count > 1 { onPlaylistAdvance?(url) }
        }
        metadataTask?.cancel()
        assetDuration = 0
        videoHasHDR = nil
        statusObservation = activePlayer?.currentItem?.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            guard item.status == .failed else { return }
            Task { @MainActor in self?.handleFailure(url: url) }
        }
        let asset = AVURLAsset(url: url)
        metadataTask = Task { [weak self] in
            let seconds = (try? await asset.load(.duration)).map { CMTimeGetSeconds($0) } ?? 0
            let tracks = (try? await asset.loadTracks(withMediaType: .video)) ?? []
            var isHDR: Bool = false
            if let track = tracks.first, let descriptions = try? await track.load(.formatDescriptions) {
                for desc in descriptions {
                    if let value = CMFormatDescriptionGetExtension(desc, extensionKey: kCMFormatDescriptionExtension_TransferFunction) as? String,
                       Self.isHDRTransfer(value) {
                        isHDR = true
                        break
                    }
                }
            }
            guard let self, !Task.isCancelled, self.currentSourceURL() == url else { return }
            guard !tracks.isEmpty else { self.handleFailure(url: url); return }
            if seconds.isFinite, seconds > 0 {
                self.assetDuration = seconds
                if let start = self.loopStart, start >= seconds, self.currentSeconds >= seconds - 0.05 {
                    self.seekActive(to: 0)
                }
            }
            self.videoHasHDR = isHDR
            self.applyVideoDynamicRange()
        }
    }

    private func handleFailure(url: URL) {
        guard currentSourceURL() == url, failedURLs.insert(url).inserted else { return }
        onLoadFailure?(url)
        if let next = nextPlaylistIndex() {
            playlistIndex = next
            rebuildPlayback()
        } else {
            teardownPlayers()
        }
    }

    private func nextPlaylistIndex() -> Int? {
        guard playlistURLs.count > 1 else { return nil }
        for delta in 1..<playlistURLs.count {
            let candidate = (playlistIndex + delta) % playlistURLs.count
            if !failedURLs.contains(playlistURLs[candidate]) { return candidate }
        }
        return nil
    }

    private nonisolated static func isHDRTransfer(_ value: String) -> Bool {
        let lower = value.lowercased()
        return lower.contains("hlg") || lower.contains("2100") || lower.contains("2084") || lower.contains("st2084") || lower.contains("pq")
    }

    private func applyVideoDynamicRange() {
        ColorSpaceRenderer.applyVideo(
            to: layerA,
            preference: dynamicRangePreference,
            screen: window?.screen,
            contentIsHDR: videoHasHDR
        )
        ColorSpaceRenderer.applyVideo(
            to: layerB,
            preference: dynamicRangePreference,
            screen: window?.screen,
            contentIsHDR: videoHasHDR
        )
    }

    private func installTimeObserver(on player: AVQueuePlayer) {
        guard loopTransition.enabled || hasCustomLoopRange else { return }
        let interval = CMTime(seconds: 0.05, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self, weak player] time in
            MainActor.assumeIsolated {
                guard let self, let player, self.activePlayer === player, !self.isCrossfading else { return }
                self.handleTick(seconds: CMTimeGetSeconds(time))
            }
        }
    }

    private func installItemEndObserver(on player: AVQueuePlayer) {
        if let playlistObserver {
            NotificationCenter.default.removeObserver(playlistObserver)
            self.playlistObserver = nil
        }
        guard let item = player.currentItem else { return }
        playlistObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self, weak player] _ in
            MainActor.assumeIsolated {
                guard let self, let player, self.activePlayer === player, !self.isCrossfading else { return }
                self.handleItemReachedEnd()
            }
        }
    }

    private func handleTick(seconds: Double) {
        guard seconds.isFinite, !isCrossfading, shouldPlay else { return }
        let duration = effectiveVideoDuration()
        let segment = VideoLoopTransitionPlan.playbackRange(loopStart: loopStart, loopEnd: loopEnd,
                                                             videoDuration: duration)
        guard let segment else { return }
        if seconds < segment.start - 0.05 {
            seekActive(to: segment.start)
            return
        }
        if seconds >= segment.end {
            // 整段结束由 AVPlayerItemDidPlayToEndTime 负责，避免同时推进两次。
            if segment.end < duration - 0.001 { handleItemReachedEnd() }
            return
        }
        guard let schedule = loopTransition.schedule(loopStart: segment.start, loopEnd: segment.end,
                                                     videoDuration: duration, currentSeconds: seconds),
              seconds >= schedule.triggerAt else { return }
        let next = nextPlaylistIndex()
        let wallDuration = (segment.end - schedule.triggerAt) / Double(max(0.1, playbackRate))
        beginCrossfade(targetStart: schedule.nextStart, nextIndex: next, fadeDuration: wallDuration)
    }

    private func effectiveVideoDuration() -> Double {
        if assetDuration > 0 { return assetDuration }
        if let duration = activePlayer?.currentItem?.duration, duration.isNumeric {
            let seconds = CMTimeGetSeconds(duration)
            if seconds.isFinite && seconds > 0 { return seconds }
        }
        return 0
    }

    private func handleItemReachedEnd() {
        guard !isCrossfading else { return }
        let segment = VideoLoopTransitionPlan.playbackRange(loopStart: loopStart, loopEnd: loopEnd,
                                                             videoDuration: effectiveVideoDuration())
        if let next = nextPlaylistIndex() {
            playlistIndex = next
            switchActiveTo(url: playlistURLs[next], startAt: segment?.start ?? 0)
        } else {
            seekActive(to: segment?.start ?? 0)
        }
    }

    private func seekActive(to start: Double) {
        guard let player = activePlayer else { return }
        let time = CMTime(seconds: start, preferredTimescale: 600)
        player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self, weak player] finished in
            guard finished else { return }
            Task { @MainActor in
                guard let self, let player, self.activePlayer === player, !self.isCrossfading else { return }
                if self.shouldPlay && player.rate == 0 { self.startPlaybackIfNeeded(player) }
            }
        }
    }

    private func switchActiveTo(url: URL, startAt: Double) {
        guard let player = activePlayer else { return }
        let item = makeItem(url: url)
        player.replaceCurrentItem(with: item)
        player.seek(to: CMTime(seconds: startAt, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        installItemEndObserver(on: player)
        loadDuration(for: url)
        startPlaybackIfNeeded(player)
        player.rate = shouldPlay ? playbackRate : 0
    }

    // MARK: - 双播放器交叉淡化

    private func beginCrossfade(targetStart: Double, nextIndex: Int?, fadeDuration: Double) {
        guard !isCrossfading, activePlayer != nil else { return }
        guard let resolvedURL = nextIndex.map({ playlistURLs[$0] }) ?? currentSourceURL() else { return }
        pendingPlaylistIndex = nextIndex
        isCrossfading = true
        crossfadeOutPlayer = activePlayer
        crossfadeWallDuration = max(0.08, fadeDuration)
        crossfadeBeganAt = 0
        crossfadeRequestedAt = ProcessInfo.processInfo.systemUptime

        let incomingPlayer = AVQueuePlayer(playerItem: makeItem(url: resolvedURL))
        configure(player: incomingPlayer, actionAtEnd: .none)
        incomingPlayer.isMuted = true
        crossfadeInPlayer = incomingPlayer

        let incomingLayer = inactiveLayer
        let outgoingLayer = activeLayer
        incomingLayer.player = incomingPlayer
        incomingLayer.opacity = 0

        // 把叠入层放到叠出层上方，保证淡入时遮盖底层而不透出桌面背景
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.insertSublayer(incomingLayer, above: outgoingLayer)
        CATransaction.commit()

        incomingPlayer.seek(
            to: CMTime(seconds: max(0, targetStart), preferredTimescale: 600),
            toleranceBefore: .zero,
            toleranceAfter: .zero
        )
        if shouldPlay {
            incomingPlayer.playImmediately(atRate: playbackRate)
        }

        crossfadeTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.crossfadeStep() }
        }
        RunLoop.main.add(timer, forMode: .common)
        crossfadeTimer = timer
    }

    private func crossfadeStep() {
        guard isCrossfading, let outPlayer = crossfadeOutPlayer, let inPlayer = crossfadeInPlayer else {
            finishCrossfade()
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        if crossfadeBeganAt == 0 {
            if inPlayer.currentItem?.status == .failed || now - crossfadeRequestedAt > 3 {
                finishCrossfade()
                return
            }
            guard inPlayer.currentItem?.status == .readyToPlay,
                  window == nil || inactiveLayer.isReadyForDisplay else { return }
            crossfadeBeganAt = now
        }
        let elapsed = now - crossfadeBeganAt
        let progress = min(1, max(0, elapsed / crossfadeWallDuration))
        let opacity = VideoLoopTransitionPlan.opacity(progress: progress)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // 下层保持不透明，上层淡入即可得到线性混合，避免两层同时透明导致画面变暗。
        activeLayer.opacity = 1
        inactiveLayer.opacity = opacity.incoming
        CATransaction.commit()

        if audioEnabled {
            outPlayer.volume = volume * (1 - opacity.incoming)
            inPlayer.volume = volume * opacity.incoming
            inPlayer.isMuted = false
        }

        if progress >= 1 {
            finishCrossfade()
        }
    }

    private func finishCrossfade() {
        crossfadeTimer?.invalidate()
        crossfadeTimer = nil
        guard isCrossfading else { return }

        let oldPlayer = crossfadeOutPlayer ?? activePlayer
        let newPlayer = crossfadeInPlayer

        if let timeObserver, let oldPlayer {
            oldPlayer.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }
        if let playlistObserver {
            NotificationCenter.default.removeObserver(playlistObserver)
            self.playlistObserver = nil
        }

        activeLayer.player = nil
        if activeIsA {
            playerA = nil
            playerB = newPlayer
        } else {
            playerB = nil
            playerA = newPlayer
        }
        activeIsA.toggle()
        if let pendingPlaylistIndex { playlistIndex = pendingPlaylistIndex }
        pendingPlaylistIndex = nil
        if let newPlayer {
            newPlayer.isMuted = !audioEnabled
            newPlayer.volume = volume
            if !shouldPlay { newPlayer.pause() }
            layerA.opacity = activeIsA ? 1 : 0
            layerB.opacity = activeIsA ? 0 : 1
            installTimeObserver(on: newPlayer)
            installItemEndObserver(on: newPlayer)
            if let url = currentSourceURL() { loadDuration(for: url) }
        }
        oldPlayer?.pause()
        oldPlayer?.removeAllItems()

        isCrossfading = false
        crossfadeOutPlayer = nil
        crossfadeInPlayer = nil
        if let item = newPlayer?.currentItem, item.duration.isNumeric, item.currentTime() >= item.duration {
            handleItemReachedEnd()
        }
    }

    private func currentSourceURL() -> URL? {
        if !playlistURLs.isEmpty {
            let safeIndex = min(max(0, playlistIndex), playlistURLs.count - 1)
            return playlistURLs[safeIndex]
        }
        return sourceURL
    }

    // MARK: - 外部控制

    func setPlayback(_ shouldPlay: Bool) {
        guard self.shouldPlay != shouldPlay else { return }
        self.shouldPlay = shouldPlay
        if !shouldPlay && isCrossfading {
            finishCrossfade()
        }
        guard let player = activePlayer else { return }
        if shouldPlay {
            if player.rate == 0 { player.play() }
            player.rate = playbackRate
        } else if player.rate != 0 {
            player.pause()
        }
    }

    func setRate(_ rate: Float) {
        let nextRate = max(0.1, min(4.0, rate))
        guard nextRate != playbackRate else { return }
        playbackRate = nextRate
        if shouldPlay { crossfadeInPlayer?.rate = playbackRate }
        guard let player = activePlayer, shouldPlay else { return }
        if player.rate != 0 { player.rate = playbackRate }
    }

    private func teardownPlayers() {
        metadataTask?.cancel()
        metadataTask = nil
        statusObservation = nil
        pendingPlaylistIndex = nil
        crossfadeInPlayer?.pause()
        crossfadeInPlayer?.removeAllItems()
        crossfadeTimer?.invalidate()
        crossfadeTimer = nil
        isCrossfading = false
        crossfadeOutPlayer = nil
        crossfadeInPlayer = nil

        if let timeObserver {
            activePlayer?.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }
        if let playlistObserver {
            NotificationCenter.default.removeObserver(playlistObserver)
            self.playlistObserver = nil
        }
        looper?.disableLooping()
        looper = nil
        for p in [playerA, playerB] {
            p?.pause()
            p?.removeAllItems()
        }
        playerA = nil
        playerB = nil
        layerA.player = nil
        layerB.player = nil
        layerA.opacity = 1
        layerB.opacity = 0
    }

    func unload() {
        reportedURL = nil
        playlistURLs = []
        sourceURL = nil
        teardownPlayers()
    }
}
