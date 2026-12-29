import AppKit
import AVFoundation
import Carbon.HIToolbox
import Combine
import CoreGraphics
import SwiftUI

// MARK: - 状态读写、自动备份恢复、配置导入导出与主色调补算

@MainActor
extension AppState {
    // MARK: - 状态持久化
    func loadState() {
        var state = PersistedState()
        switch initialStateOutcome {
        case .fresh:
            break
        case .loaded(let decoded):
            state = decoded
        case .recovered(let decoded, let backup, let quarantined):
            state = decoded
            pendingStateNotice = StateNotice(
                title: L10n.t("配置文件已损坏，已从备份恢复"),
                detail: L10n.t("备份：%@；损坏的文件已另存为 %@", backup.lastPathComponent, quarantined.lastPathComponent)
            )
        case .corrupt(let quarantined):
            pendingStateNotice = StateNotice(
                title: L10n.t("配置文件已损坏，无法读取"),
                detail: L10n.t("已使用默认设置启动。损坏的文件已另存为 %@", quarantined.lastPathComponent)
            )
        }

        applyStateFields(state)
        initialStateOutcome = .fresh
        requestLibraryWork(local: true, subscriptions: !folderSubscriptions.isEmpty, initial: true)
    }

    func applyStateFields(_ state: PersistedState) {
        excludedSources = state.excludedSources
        wallpapers = state.wallpapers.compactMap(library.localRecord).filter { !excludedSources.contains($0.source) }
        favorites = state.favorites
        playlists = state.playlists
        rotationPlaylistID = state.rotationPlaylistID
        currentWallpaperID = state.currentWallpaperID
        perScreenAssignments = state.perScreenAssignments
        followMainDisplays = state.followMainDisplays
        displayMode = state.displayMode
        rotationEnabled = state.rotationEnabled
        rotationInterval = state.rotationInterval
        rotationOrder = state.rotationOrder
        lastRotationDate = state.lastRotationDate
        scheduleEnabled = state.scheduleEnabled
        scheduleWallpapers = state.scheduleWallpapers
        scheduleStartHours = state.scheduleStartHours
        pauseOnFullscreen = state.pauseOnFullscreen
        pauseOnBattery = state.pauseOnBattery
        pauseOnBatteryLockScreen = state.pauseOnBatteryLockScreen
        parallaxEnabled = state.parallaxEnabled
        glowEnabled = state.glowEnabled
        keepWallpaperOnQuit = state.keepWallpaperOnQuit
        playbackRate = state.playbackRate
        stillFrame = state.stillFrame
        parallaxStrength = state.parallaxStrength
        glowStrength = state.glowStrength
        perDisplayRotationPlaylist = state.perDisplayRotationPlaylist
        fillMode = state.fillMode
        fillFocus = state.fillFocus
        adjustment = state.adjustment.normalized
        lockWallpaperID = state.lockWallpaperID
        ignoredAppBundleIDs = state.ignoredAppBundleIDs
        schedulePlaylists = state.schedulePlaylists
        weekendPlaylistID = state.weekendPlaylistID
        menuBarShowName = state.menuBarShowName
        appLanguage = state.appLanguage
        menuBarShowThumbnail = state.menuBarShowThumbnail
        nightDimEnabled = state.nightDimEnabled
        videoPlaylistEnabled = state.videoPlaylistEnabled
        videoPlaylistID = state.videoPlaylistID
        scheduledTasks = state.scheduledTasks
        lastTaskTrigger = state.lastTaskTriggers
        folderSubscriptions = library.normalizedSubscriptions(state.folderSubscriptions)
        usageStats = state.usageStats
        appearanceWallpaper = state.appearanceWallpaper
        previousWallpaperID = state.previousWallpaperID
        videoLoopStart = state.videoLoopStart
        videoLoopEnd = state.videoLoopEnd
        videoLoopTransitionEnabled = state.videoLoopTransitionEnabled
        videoLoopTransitionDuration = state.videoLoopTransitionDuration
        dynamicRangePreference = DynamicRangePreference(rawValue: state.dynamicRangePreference) ?? .automatic
        thumbnailCacheAutoCleanEnabled = state.thumbnailCacheAutoCleanEnabled
        thumbnailCacheLimitMB = CacheMaintenancePolicy.clampedLimitMB(state.thumbnailCacheLimitMB)
        thumbnailCacheRemoveOrphans = state.thumbnailCacheRemoveOrphans
        videoAudioEnabled = state.videoAudioEnabled
        videoVolume = state.videoVolume
        collageEnabled = state.collageEnabled
        collageWallpaperIDs = state.collageWallpaperIDs
        scenes = state.scenes
        currentSceneID = state.currentSceneID
        launchAtLogin = state.launchAtLogin
        showInMenuBar = state.showInMenuBar
        showDockIcon = state.showDockIcon
        hotKeyEnabled = state.hotKeyEnabled
        hasCompletedOnboarding = state.hasCompletedOnboarding
        recentWallpaperIDs = state.recentWallpaperIDs
        nextHotKey = state.nextHotKey
        pauseHotKey = state.pauseHotKey
        randomHotKey = state.randomHotKey
        openMainHotKey = state.openMainHotKey
        previousHotKey = state.previousHotKey
        appRules = state.appRules

        isLoaded = true
        appearanceOverrideSuspended = false
        playingVideoIDs = [:]
        usageTrackingIDs = []
        usageTrackingStart = nil

        if let saved = currentWallpaperID, wallpaper(id: saved) == nil {
            currentWallpaperID = nil
        }
        perScreenAssignments = perScreenAssignments.filter { wallpaper(id: $0.value) != nil }
        pruneDanglingReferences()
    }

    func snapshot() -> PersistedState {
        PersistedState(
            wallpapers: wallpapers,
            favorites: favorites,
            excludedSources: excludedSources,
            playlists: playlists,
            rotationPlaylistID: rotationPlaylistID,
            currentWallpaperID: currentWallpaperID,
            perScreenAssignments: perScreenAssignments,
            followMainDisplays: followMainDisplays,
            displayMode: displayMode,
            rotationEnabled: rotationEnabled,
            rotationInterval: rotationInterval,
            rotationOrder: rotationOrder,
            lastRotationDate: lastRotationDate,
            scheduleEnabled: scheduleEnabled,
            scheduleWallpapers: scheduleWallpapers,
            scheduleStartHours: scheduleStartHours,
            pauseOnFullscreen: pauseOnFullscreen,
            pauseOnBattery: pauseOnBattery,
            pauseOnBatteryLockScreen: pauseOnBatteryLockScreen,
            parallaxEnabled: parallaxEnabled,
            glowEnabled: glowEnabled,
            keepWallpaperOnQuit: keepWallpaperOnQuit,
            playbackRate: playbackRate,
            stillFrame: stillFrame,
            parallaxStrength: parallaxStrength,
            glowStrength: glowStrength,
            perDisplayRotationPlaylist: perDisplayRotationPlaylist,
            fillMode: fillMode,
            fillFocus: fillFocus,
            adjustment: adjustment,
            lockWallpaperID: lockWallpaperID,
            ignoredAppBundleIDs: ignoredAppBundleIDs,
            schedulePlaylists: schedulePlaylists,
            weekendPlaylistID: weekendPlaylistID,
            appLanguage: appLanguage,
            menuBarShowName: menuBarShowName,
            menuBarShowThumbnail: menuBarShowThumbnail,
            nightDimEnabled: nightDimEnabled,
            videoPlaylistEnabled: videoPlaylistEnabled,
            videoPlaylistID: videoPlaylistID,
            scheduledTasks: scheduledTasks,
            lastTaskTriggers: lastTaskTrigger,
            folderSubscriptions: folderSubscriptions,
            usageStats: usageStats,
            appearanceWallpaper: appearanceWallpaper,
            previousWallpaperID: previousWallpaperID,
            videoLoopStart: videoLoopStart,
            videoLoopEnd: videoLoopEnd,
            videoLoopTransitionEnabled: videoLoopTransitionEnabled,
            videoLoopTransitionDuration: videoLoopTransitionDuration,
            dynamicRangePreference: dynamicRangePreference.rawValue,
            thumbnailCacheAutoCleanEnabled: thumbnailCacheAutoCleanEnabled,
            thumbnailCacheLimitMB: thumbnailCacheLimitMB,
            thumbnailCacheRemoveOrphans: thumbnailCacheRemoveOrphans,
            videoAudioEnabled: videoAudioEnabled,
            videoVolume: videoVolume,
            collageEnabled: collageEnabled,
            collageWallpaperIDs: collageWallpaperIDs,
            usageTrackingStart: usageTrackingStart,
            scenes: scenes,
            currentSceneID: currentSceneID,
            launchAtLogin: launchAtLogin,
            showInMenuBar: showInMenuBar,
            showDockIcon: showDockIcon,
            hotKeyEnabled: hotKeyEnabled,
            hasCompletedOnboarding: hasCompletedOnboarding,
            recentWallpaperIDs: recentWallpaperIDs,
            nextHotKey: nextHotKey,
            pauseHotKey: pauseHotKey,
            randomHotKey: randomHotKey,
            openMainHotKey: openMainHotKey,
            previousHotKey: previousHotKey,
            appRules: appRules
        )
    }

    func saveState() {
        guard isLoaded else { return }
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let state = self.snapshot()
            let store = self.stateStore
            AppState.saveQueue.async { [weak self] in
                if let error = store.write(state) {
                    Task { @MainActor [weak self] in
                        self?.handleStateWriteFailure(error)
                    }
                }
            }
        }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    func saveStateImmediately() {
        guard isLoaded else { return }
        pendingSave?.cancel()
        pendingSave = nil
        let state = snapshot()
        // 等待此前发出的异步保存，避免旧快照在退出或切换配置之后才落盘。
        if let error = AppState.saveQueue.sync(execute: { stateStore.write(state) }) {
            handleStateWriteFailure(error)
        }
    }

    func handleStateWriteFailure(_ error: StateStore.WriteError) {
        let reason: String
        switch error {
        case .encodeFailed: reason = L10n.t("状态数据编码失败")
        case .writeFailed: reason = L10n.t("磁盘写入失败（空间不足或无权限）")
        case .verifyFailed: reason = L10n.t("写入结果校验未通过")
        }
        scheduleToast(L10n.t("设置未能保存：%@", reason), kind: .warning)
    }

    func presentPendingStateNotice() {
        guard let notice = pendingStateNotice else { return }
        pendingStateNotice = nil
        scheduleToast(notice.title, kind: .warning, actionTitle: L10n.t("查看详情")) { [weak self] in
            guard let self else { return }
            self.scheduleToast(notice.detail, kind: .warning)
        }
    }

    @discardableResult
    func exportConfiguration(to url: URL) -> Bool {
        saveStateImmediately()
        let bundle = ConfigBundle(state: snapshot())
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(bundle)
            try data.write(to: url, options: .atomic)
            scheduleToast(L10n.t("配置已导出到 %@", url.lastPathComponent))
            return true
        } catch {
            Log.state.error("导出配置失败 error=\(error.localizedDescription, privacy: .public)")
            scheduleToast(L10n.t("导出配置失败：%@", error.localizedDescription), kind: .warning)
            return false
        }
    }

    @discardableResult
    func importConfiguration(from url: URL) -> Bool {
        guard let data = try? Data(contentsOf: url) else {
            scheduleToast(L10n.t("无法读取配置文件"), kind: .warning)
            return false
        }
        let importedState: PersistedState
        if let bundle = Self.decodeConfigBundle(from: data), bundle.format == "deskglow-config", bundle.formatVersion == 1 {
            importedState = bundle.state
        } else if let raw = StateStore.decodeState(from: data) {
            importedState = raw
        } else {
            scheduleToast(L10n.t("配置文件格式无效"), kind: .warning)
            return false
        }

        // 导入前把当前有效配置写入一份安全备份，避免误导入后无法回退（可在「恢复自动备份」列表中找回）
        guard stateStore.writeBackup(snapshot(), prefix: "state-import") != nil else {
            scheduleToast(L10n.t("无法备份当前配置，已取消操作"), kind: .warning)
            return false
        }

        applyStateFields(importedState)
        // 导入的配置里记录的壁纸路径可能来自另一台机器，立即与本机壁纸库核对
        reconcileAndSaveAfterConfigSwap(toastKey: "配置已导入")
        return true
    }

    /// 导入配置或恢复备份后的统一切换收尾：核对壁纸库、清理悬空引用、重载监听/快捷键/系统集成并立即落盘。
    private func reconcileAndSaveAfterConfigSwap(toastKey: String) {
        libraryGeneration += 1
        deferredNotice = nil
        dismissToast()
        lastAppliedScheduleSlot = nil
        colorExtractionAttempted.removeAll()
        brokenWallpaperIDs.removeAll()
        smartFocusCache.removeAll()
        ImageLoader.clearCache()
        thumbnails.removeAll()
        systemDesktop.stillFrameOffset = stillFrame
        if isRunning {
            applyStoredLanguage()
            launchAtLogin = LoginItemManager.isEnabled
            refreshSubscriptionWatchers()
            setupHotKeys()
            updateSystemIntegration()
            updateAppRuleOverride()
            startTimers()
            refreshDesktop()
        }
        saveStateImmediately()
        requestLibraryWork(local: true, subscriptions: true, notice: toastKey)
    }

    func configurationBackups() -> [URL] {
        stateStore.backups()
    }

    @discardableResult
    func restoreConfiguration(from backup: URL) -> Bool {
        guard let data = try? Data(contentsOf: backup),
              let decoded = StateStore.decodeState(from: data) else {
            scheduleToast(L10n.t("备份文件无效"), kind: .warning)
            return false
        }
        // 手动恢复备份前也先留一份当前配置快照，防止误点恢复后无法找回刚才的配置
        guard stateStore.writeBackup(snapshot(), prefix: "state-import") != nil else {
            scheduleToast(L10n.t("无法备份当前配置，已取消操作"), kind: .warning)
            return false
        }
        applyStateFields(decoded)
        reconcileAndSaveAfterConfigSwap(toastKey: "已恢复备份")
        return true
    }

    nonisolated private static func decodeConfigBundle(from data: Data) -> ConfigBundle? {
        let d1 = JSONDecoder()
        d1.dateDecodingStrategy = .iso8601
        if let b = try? d1.decode(ConfigBundle.self, from: data) { return b }
        return try? JSONDecoder().decode(ConfigBundle.self, from: data)
    }

    func backfillDominantColors() {
        let pending = wallpapers.filter {
            $0.dominantColorHex == nil && !colorExtractionAttempted.contains($0.id) && !brokenWallpaperIDs.contains($0.id)
        }
        runColorExtraction(for: pending, silent: true)
    }

    func analyzeDominantColors(forceAll: Bool) {
        let pending = forceAll
            ? wallpapers.filter { !brokenWallpaperIDs.contains($0.id) }
            : wallpapers.filter { $0.dominantColorHex == nil && !colorExtractionAttempted.contains($0.id) }
        runColorExtraction(for: pending, silent: false)
    }

    func runColorExtraction(for items: [Wallpaper], silent: Bool) {
        guard !colorExtractionInFlight, !items.isEmpty else {
            if !silent && items.isEmpty {
                scheduleToast(L10n.t("主色调已是最新，无需重新分析"), kind: .info)
            }
            return
        }
        colorExtractionInFlight = true
        for item in items { colorExtractionAttempted.insert(item.id) }
        isExtractingColors = true
        if !silent {
            scheduleToast(L10n.t("正在分析 %@ 张壁纸的主色调…", String(items.count)), kind: .info)
        }
        Task.detached(priority: .utility) { [weak self] in
            let results: [UUID: DominantColorResult] = await withTaskGroup(
                of: (UUID, DominantColorResult?).self,
                returning: [UUID: DominantColorResult].self
            ) { group in
                var collected: [UUID: DominantColorResult] = [:]
                var next = 0
                let initial = min(3, items.count)
                for _ in 0..<initial {
                    let index = next
                    next += 1
                    group.addTask { (items[index].id, DominantColorExtractor.extract(for: items[index])) }
                }
                while let (id, result) = await group.next() {
                    if let result { collected[id] = result }
                    if next < items.count {
                        let index = next
                        next += 1
                        group.addTask { (items[index].id, DominantColorExtractor.extract(for: items[index])) }
                    }
                }
                return collected
            }
            let versions = Dictionary(items.lazy.map { ($0.id, $0.mediaVersion) }, uniquingKeysWith: { first, _ in first })
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.colorExtractionInFlight = false
                self.isExtractingColors = false
                let validIDs = Set(results.keys.filter { self.wallpaper(id: $0)?.mediaVersion == versions[$0] })
                self.editMetadata(ids: validIDs, indexForSearch: true) { item in
                    guard let found = results[item.id] else { return }
                    item.dominantColorHex = found.hex
                    item.colorFamilyRaw = found.family.rawValue
                }
                if !silent {
                    self.scheduleToast(validIDs.isEmpty ? L10n.t("未能提取到主色调，请检查壁纸文件是否可读")
                        : L10n.t("已完成 %@ 张壁纸的主色调分析", String(validIDs.count)))
                }
                // 提取期间导入或替换的文件继续补算，失败项不会无限重试。
                if self.isRunning { self.backfillDominantColors() }
            }
        }
    }

    @discardableResult
    func setAppLanguage(_ language: AppLanguage) -> Bool {
        appLanguage = language.rawValue
        saveState()
        return L10n.setLanguage(language)
    }

    func applyStoredLanguage() {
        let language = AppLanguage(rawValue: appLanguage) ?? .system
        L10n.setLanguage(language)
    }
}
