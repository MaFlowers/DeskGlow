import AppKit
import AVFoundation
import Carbon.HIToolbox
import Combine
import CoreGraphics
import SwiftUI

// MARK: - 桌面计划生成、窗口渲染同步与外观/播放参数下发

@MainActor
extension AppState {
    func setAdjustment(_ value: WallpaperAdjustment) {
        let normalized = value.normalized
        adjustment = normalized
        // 参数连续拖动时只更新滤镜，不重建窗口
        windowManager.setAdjustment(normalized)
        saveState()
    }

    func refreshDesktop() {
        guard isRunning else { updateUsageTracking(); return }
        windowManager.apply(windowPlan(includeAppRule: true), paused: shouldPausePlayback)
        let playing = windowManager.playingVideoIDs
        if playingVideoIDs != playing { playingVideoIDs = playing }
        updateUsageTracking()
        syncSystemDesktop(windowPlan(includeAppRule: false))
    }

    func videoDidAdvance(displayID: String, id: UUID) {
        guard videoPlaylistEnabled, !collageEnabled, playingVideoIDs[displayID] != id,
              displays.contains(where: { $0.id == displayID }),
              wallpaperForDisplay(displayID)?.kind == .video, wallpaper(id: id)?.kind == .video else { return }
        playingVideoIDs[displayID] = id
        updateUsageTracking()
    }

    func handleWallpaperLoadFailure(_ wallpaper: Wallpaper, _ failure: ImageLoader.LoadFailure) {
        brokenWallpaperIDs.insert(wallpaper.id)
        let reason: String
        switch failure {
        case .missing: reason = L10n.t("文件不存在或已被移动")
        case .empty: reason = L10n.t("文件为空")
        case .tooLarge: reason = L10n.t("文件过大，无法解码")
        case .unreadable: reason = L10n.t("文件格式不受支持或已损坏")
        case .decodeFailed: reason = L10n.t("图像数据已损坏")
        }
        scheduleToast(
            L10n.t("无法显示壁纸「%@」：%@", String(wallpaper.shortName), reason),
            kind: .warning,
            actionTitle: L10n.t("只移除引用")
        ) { [weak self] in
            self?.removeReferenceOnly(wallpaper)
        }
    }

    func windowPlan(includeAppRule: Bool) -> WallpaperWindowManager.Plan {
        let mainID = displays.first(where: { $0.isMain })?.id ?? displays.first?.id
        let overlay = includeAppRule ? currentAppRuleOverlay() : nil
        let baseCurrent = resolvedGlobalWallpaper
        let spec = WallpaperRules.plan(
            displayIDs: displays.map { $0.id },
            mode: displayMode,
            currentWallpaper: baseCurrent,
            assignments: perScreenAssignments,
            wallpapers: wallpapers,
            followMainDisplays: followMainDisplays,
            mainDisplayID: mainID,
            appRuleWallpaper: nil,
            appRuleOverlay: overlay,
            includeAppRule: includeAppRule
        )
        var plan = WallpaperWindowManager.Plan()
        plan.perScreen = spec.perScreen
        plan.spanWallpaper = spec.spanWallpaper
        plan.mode = spec.mode
        plan.parallax = parallaxEnabled
        plan.glow = glowEnabled
        plan.parallaxStrength = parallaxStrength
        plan.glowStrength = glowStrength
        plan.playbackRate = playbackRate
        plan.fillMode = fillMode
        plan.fillFocus = resolvedFillFocus()
        plan.adjustment = adjustment.normalized
        plan.nightDim = nightDimEnabled && TimeSlot.current(startHours: scheduleStartHours) == .night
        plan.overlayDisplayIDs = Set(overlay?.keys.map { $0 } ?? [])
        if includeAppRule && videoPlaylistEnabled && spec.perScreen.values.contains(where: { $0.kind == .video }) {
            plan.videoPlaylist = videoPlaylistItems()
        }
        plan.videoLoopStart = videoLoopStart
        plan.videoLoopEnd = videoLoopEnd
        plan.videoLoopTransitionEnabled = videoLoopTransitionEnabled
        plan.videoLoopTransitionDuration = videoLoopTransitionDuration
        plan.dynamicRangePreference = dynamicRangePreference
        plan.videoAudioEnabled = videoAudioEnabled
        plan.videoVolume = videoVolume
        plan.collageWallpapers = collageEnabled ? WallpaperRules.collageItems(collageWallpaperIDs, wallpapers: wallpapers) : []
        return plan
    }

    func videoPlaylistItems() -> [Wallpaper] {
        if let playlistID = videoPlaylistID,
           let playlist = playlists.first(where: { $0.id == playlistID }) {
            let items = playlist.wallpaperIDs.compactMap { wallpaper(id: $0) }.filter { $0.kind == .video }
            if !items.isEmpty { return items }
        }
        return wallpapers.filter { $0.kind == .video }
    }

    func resolvedFillFocus() -> FillFocus {
        guard fillFocus == .auto else { return fillFocus }
        let focusTarget: Wallpaper? = {
            if let main = mainDisplayID, let item = wallpaperForDisplay(main) { return item }
            return currentWallpaper ?? displays.first.flatMap({ wallpaperForDisplay($0.id) })
        }()
        guard let current = focusTarget else { return .center }
        if let cached = smartFocusCache[current.id] { return cached }
        smartFocusCache[current.id] = .center
        let id = current.id
        let url = current.url
        Task.detached(priority: .utility) {
            let focus = ImageSaliency.smartFocus(for: url)
            await MainActor.run { [weak self] in
                guard let self else { return }
                guard self.wallpaperIndex[id]?.mediaVersion == current.mediaVersion else { return }
                self.smartFocusCache[id] = focus
                if self.fillFocus == .auto { self.refreshDesktop() }
            }
        }
        return .center
    }

    func syncSystemDesktop(_ plan: WallpaperWindowManager.Plan) {
        if keepWallpaperOnQuit {
            systemDesktop.sync(plan: plan)
        } else {
            systemDesktop.restoreOriginal()
        }
    }

    func currentDesktopPlan() -> WallpaperWindowManager.Plan {
        var plan = windowPlan(includeAppRule: false)
        // 退出或手动同步时使用正在播放片段的封面，不随每次片段切换写系统桌面。
        for (display, id) in playingVideoIDs where plan.perScreen[display]?.kind == .video {
            if let item = wallpaper(id: id), item.kind == .video { plan.perScreen[display] = item }
        }
        return plan
    }

    func prepareForTermination() -> Task<Void, Never>? {
        rotationTimer?.invalidate()
        scheduleTimer?.invalidate()
        updateUsageTracking(stop: true)
        guard isRunning, keepWallpaperOnQuit else { return nil }
        let plan = currentDesktopPlan()
        if systemDesktop.hasLockOverride { systemDesktop.clearLockOverride(plan: plan) }
        else { systemDesktop.sync(plan: plan) }
        return systemDesktop.pendingSync
    }

    func setKeepWallpaperOnQuit(_ value: Bool) {
        keepWallpaperOnQuit = value
        saveState()
        guard isRunning else { return }
        if value {
            systemDesktop.sync(plan: currentDesktopPlan())
        } else {
            systemDesktop.restoreOriginal()
        }
    }

    var shouldPausePlayback: Bool {
        if isSleeping || isSessionInactive || isManuallyPaused { return true }
        if pauseOnFullscreen && isFullscreenAppActive { return true }
        if pauseOnBattery && isOnBattery { return true }
        if pauseOnBatteryLockScreen && isScreenLocked { return true }
        return false
    }

    // MARK: - 应用壁纸
    func beginExplicitSelection() {
        if collageEnabled { collageEnabled = false }
        if !appearanceWallpaper.isEmpty { appearanceOverrideSuspended = true }
        if rotationEnabled { restartRotationClock() }
    }

    func rememberPreviousMain(replacingWith next: UUID?) {
        let oldID = displayMode == .custom
            ? mainDisplayID.flatMap { wallpaperForDisplay($0)?.id }
            : resolvedGlobalWallpaper?.id
        if let oldID, oldID != next { previousWallpaperID = oldID }
    }

    func apply(_ wallpaper: Wallpaper, toDisplay displayID: String? = nil) {
        guard let item = wallpaperIndex[wallpaper.id] else { return }
        let selectedDisplay = displays.first { $0.id == focusedDisplayID }?.id ?? mainDisplayID
        if let target = displayID ?? (displayMode == .custom ? selectedDisplay : nil) {
            guard let display = displays.first(where: { $0.id == target }) else { return }
            setDisplayWallpaper(item.id, displayID: target)
            scheduleToast(L10n.t("已在 %@ 应用「%@」", display.name, item.shortName))
            return
        }
        rememberPreviousMain(replacingWith: item.id)
        beginExplicitSelection()
        currentWallpaperID = item.id
        noteWallpapersUsed([item.id])
        refreshDesktop()
        saveState()
        let span = displayMode == .extend && displays.count > 1 && item.kind == .image
        scheduleToast(L10n.t(span ? "toast.spanApplied" : "toast.applied", item.shortName))
    }

    /// 统计每张实际可见壁纸的时间，镜像或跟随时同一张只计算一次。
    func updateUsageTracking(stop: Bool = false, now: Date = Date()) {
        let tracking = !stop && !isSleeping && !isSessionInactive && !isScreenLocked
        let visible = tracking ? Set(activeWallpapers.map(\.id)) : []
        guard visible != usageTrackingIDs || stop else { return }
        if let start = usageTrackingStart, !usageTrackingIDs.isEmpty {
            let elapsed = max(0, now.timeIntervalSince(start))
            var stats = usageStats
            for id in usageTrackingIDs where wallpaperIndex[id] != nil {
                stats[id, default: WallpaperUsage()].totalSeconds += elapsed
            }
            usageStats = stats
        }
        usageTrackingIDs = visible
        usageTrackingStart = visible.isEmpty ? nil : now
    }

    func noteWallpapersUsed(_ ids: [UUID], now: Date = Date()) {
        var seen = Set<UUID>()
        let used = ids.filter { wallpaperIndex[$0] != nil && seen.insert($0).inserted }
        guard !used.isEmpty else { return }
        var stats = usageStats
        var recent = recentWallpaperIDs
        for id in used.reversed() {
            recent = WallpaperRules.recordingRecent(recent, id: id)
            if stats[id, default: WallpaperUsage()].count < Int.max {
                stats[id, default: WallpaperUsage()].count += 1
            }
        }
        recentWallpaperIDs = recent
        usageStats = stats
        var items = wallpapers
        for i in items.indices where seen.contains(items[i].id) { items[i].lastUsedAt = now }
        wallpapers = items
    }

    func applyPreviousWallpaper() {
        guard let previous = previousWallpaperID, let item = wallpaper(id: previous) else {
            scheduleToast(L10n.t("toast.noPrevious"), kind: .info)
            return
        }
        let main = displayMode == .custom ? mainDisplayID : nil
        let current = main.map { wallpaperForDisplay($0)?.id } ?? resolvedGlobalWallpaper?.id
        guard current != previous else {
            scheduleToast(L10n.t("toast.noPrevious"), kind: .info)
            return
        }
        apply(item, toDisplay: main)
        scheduleToast(L10n.t("toast.previous", item.shortName))
    }

    func setFavorites(_ ids: Set<UUID>, enabled: Bool) {
        if enabled { favorites.formUnion(ids.filter { wallpaperIndex[$0] != nil }) }
        else { favorites.subtract(ids) }
        saveState()
    }

    func toggleFavorite(_ wallpaper: Wallpaper) {
        if favorites.contains(wallpaper.id) {
            favorites.remove(wallpaper.id)
        } else {
            favorites.insert(wallpaper.id)
        }
        saveState()
    }

    func setFillMode(_ mode: WallpaperFillMode) {
        fillMode = mode
        refreshDesktop()
        saveState()
    }

    func setFillFocus(_ focus: FillFocus) {
        fillFocus = focus
        refreshDesktop()
        saveState()
    }

    func setLockWallpaper(_ id: UUID?) {
        lockWallpaperID = id
        saveState()
    }

    func setMenuBarShowName(_ value: Bool) {
        menuBarShowName = value
        saveState()
    }

    func setMenuBarShowThumbnail(_ value: Bool) {
        menuBarShowThumbnail = value
        saveState()
    }

    func setNightDim(_ value: Bool) {
        nightDimEnabled = value
        refreshScheduleTimer()
        refreshDesktop()
        saveState()
    }

    func setVideoPlaylistEnabled(_ value: Bool) {
        videoPlaylistEnabled = value
        refreshDesktop()
        saveState()
    }

    func setVideoPlaylist(_ id: UUID?) {
        videoPlaylistID = id
        refreshDesktop()
        saveState()
    }

    func setParallax(_ value: Bool) {
        parallaxEnabled = value
        applyInteractiveSettings()
        saveState()
    }

    func setGlow(_ value: Bool) {
        glowEnabled = value
        applyInteractiveSettings()
        saveState()
    }

    func setParallaxStrength(_ strength: ParallaxStrength) {
        parallaxStrength = strength
        applyInteractiveSettings()
        saveState()
    }

    func setGlowStrength(_ strength: GlowStrength) {
        glowStrength = strength
        applyInteractiveSettings()
        saveState()
    }

    func applyInteractiveSettings() {
        windowManager.setInteractive(
            parallax: parallaxEnabled,
            glow: glowEnabled,
            parallaxStrength: parallaxStrength,
            glowStrength: glowStrength
        )
    }

    func setPlaybackRate(_ rate: Double) {
        playbackRate = VideoPlaybackRate.closest(rate).rawValue
        windowManager.setPlaybackRate(playbackRate)
        saveState()
    }

    func setStillFrame(_ frame: Double) {
        stillFrame = VideoStillFrame.closest(frame).rawValue
        systemDesktop.stillFrameOffset = stillFrame
        if isRunning && keepWallpaperOnQuit { systemDesktop.sync(plan: currentDesktopPlan()) }
        saveState()
    }

    // MARK: - 外观壁纸
    func setAppearanceWallpaper(light: UUID?, dark: UUID?) {
        appearanceWallpaper = AppearanceWallpaper(lightID: light, darkID: dark)
        appearanceOverrideSuspended = false
        refreshDesktop()
        saveState()
    }

    func setSystemDark(_ isDark: Bool) {
        guard isDark != isSystemDark else { return }
        isSystemDark = isDark
        appearanceOverrideSuspended = false
        if !appearanceWallpaper.isEmpty {
            refreshDesktop()
        }
    }

    // MARK: - 视频循环区间与音频
    func setVideoLoop(start: Double?, end: Double?) {
        // 校验：结束时间必须大于开始时间，否则视为整段循环
        if let start, let end, end > start {
            videoLoopStart = max(0, start)
            videoLoopEnd = end
        } else if let end, end > 0 {
            videoLoopStart = 0
            videoLoopEnd = end
        } else {
            videoLoopStart = nil
            videoLoopEnd = nil
        }
        refreshDesktop()
        saveState()
    }

    func setDynamicRangePreference(_ preference: DynamicRangePreference) {
        dynamicRangePreference = preference
        windowManager.apply(windowPlan(includeAppRule: true), paused: shouldPausePlayback)
        saveState()
    }

    func setVideoLoopTransition(enabled: Bool, duration: Double? = nil) {
        videoLoopTransitionEnabled = enabled
        if let duration {
            videoLoopTransitionDuration = VideoLoopTransitionPlan.clampedDuration(duration)
        }
        // 复用当前播放器，仅重建播放计划，避免重建窗口闪烁
        windowManager.apply(windowPlan(includeAppRule: true), paused: shouldPausePlayback)
        saveState()
    }

    func setVideoAudio(enabled: Bool, volume: Double? = nil) {
        videoAudioEnabled = enabled
        if let volume { videoVolume = min(1, max(0, volume)) }
        refreshDesktop()
        saveState()
    }

    // MARK: - 拼贴
    func setCollageItem(_ id: UUID?, at slot: Int) {
        var ids = collageWallpaperIDs
        guard slot >= 0, slot <= ids.count, slot < 4 else { return }
        if let id {
            guard wallpaperIndex[id] != nil, !ids.contains(id) else { return }
            if slot == ids.count { ids.append(id) } else { ids[slot] = id }
        } else {
            guard slot < ids.count else { return }
            ids.remove(at: slot)
        }
        setCollage(enabled: !ids.isEmpty, ids: ids)
    }

    func setCollage(enabled: Bool, ids: [UUID]? = nil) {
        var seen = Set<UUID>()
        var selected = (ids ?? collageWallpaperIDs).filter { wallpaperIndex[$0] != nil && seen.insert($0).inserted }
        if enabled && selected.isEmpty && ids == nil {
            selected = wallpapers.prefix(4).map(\.id)
        }
        collageWallpaperIDs = Array(selected.prefix(4))
        collageEnabled = enabled && !collageWallpaperIDs.isEmpty
        if rotationEnabled { restartRotationClock() }
        refreshDesktop()
        saveState()
    }
}
