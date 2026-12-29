import AppKit
import AVFoundation
import Carbon.HIToolbox
import Combine
import CoreGraphics
import SwiftUI

// MARK: - 快捷键、开机启动、系统监听、生命周期与轻提示

@MainActor
extension AppState {
    static func currentScreenLocked() -> Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return (session["CGSSessionScreenIsLocked"] as? Bool) ?? false
    }

    func setPauseOnFullscreen(_ value: Bool) {
        pauseOnFullscreen = value
        refreshDesktop()
        saveState()
    }

    func setPauseOnBattery(_ value: Bool) {
        pauseOnBattery = value
        refreshDesktop()
        saveState()
    }

    func setPauseOnBatteryLockScreen(_ value: Bool) {
        pauseOnBatteryLockScreen = value
        refreshDesktop()
        saveState()
    }

    func setLaunchAtLogin(_ value: Bool) {
        if LoginItemManager.setEnabled(value) {
            launchAtLogin = value
        } else {
            launchAtLogin = LoginItemManager.isEnabled
            scheduleToast(L10n.t("无法修改开机启动，请先将 DeskGlow 放入「应用程序」文件夹后重试"), kind: .warning)
        }
        saveState()
    }

    func setShowInMenuBar(_ value: Bool) {
        if !value && !showDockIcon {
            scheduleToast(L10n.t("请先开启「在程序坞显示图标」，否则将无法重新打开 DeskGlow"), kind: .warning)
            return
        }
        showInMenuBar = value
        saveState()
    }

    func setShowDockIcon(_ value: Bool) {
        showDockIcon = value
        if !value && !showInMenuBar {
            showInMenuBar = true
        }
        updateSystemIntegration()
        saveState()
    }

    func setHotKeyEnabled(_ value: Bool) {
        hotKeyEnabled = value
        saveState()
        setupHotKeys()
    }

    func completeOnboarding() {
        hasCompletedOnboarding = true
        saveState()
    }

    func replayOnboarding() {
        hasCompletedOnboarding = false
    }

    // MARK: - 缩略图缓存自动回收（D3）

    func setThumbnailCacheAutoClean(enabled: Bool) {
        thumbnailCacheAutoCleanEnabled = enabled
        saveState()
        if enabled {
            maintainThumbnailCache(silent: true, forceBypassCooldown: true)
        }
    }

    func setThumbnailCacheLimitMB(_ mb: Int) {
        thumbnailCacheLimitMB = CacheMaintenancePolicy.clampedLimitMB(mb)
        saveState()
        if thumbnailCacheAutoCleanEnabled {
            maintainThumbnailCache(silent: true, forceBypassCooldown: true)
        }
    }

    func setThumbnailCacheRemoveOrphans(_ enabled: Bool) {
        thumbnailCacheRemoveOrphans = enabled
        saveState()
        if enabled && thumbnailCacheAutoCleanEnabled {
            maintainThumbnailCache(silent: true, forceBypassCooldown: true)
        }
    }

    /// 触发一次缓存整理；返回是否已受理任务。
    @discardableResult
    func maintainThumbnailCache(
        silent: Bool = true,
        removeOrphans: Bool? = nil,
        enforceLimit: Bool = true,
        forceBypassCooldown: Bool = false,
        completion: (@MainActor (CacheMaintenancePolicy.Plan) -> Void)? = nil
    ) -> Bool {
        guard !thumbnailCacheManager.isMaintaining else { return false }
        if silent && !thumbnailCacheAutoCleanEnabled {
            return false
        }
        if silent && !forceBypassCooldown {
            if let last = lastSilentCacheCleanAt, Date().timeIntervalSince(last) < 120 {
                return false
            }
            lastSilentCacheCleanAt = Date()
        }
        let validIDs = Set(wallpapers.map { $0.id })
        var protected = Set(activeWallpapers.map { $0.id })
        protected.formUnion(perScreenAssignments.values)
        thumbnailCacheManager.runMaintenance(
            validIDs: validIDs,
            protectedIDs: protected,
            limitMB: thumbnailCacheLimitMB,
            removeOrphans: removeOrphans ?? (silent ? thumbnailCacheRemoveOrphans : true),
            enforceLimit: enforceLimit,
            onOrphansRemoved: nil,
            completion: { [weak self] plan in
                guard let self else { return }
                var removedIDs = Set<UUID>()
                for name in plan.evictedNames {
                    if let wid = CacheMaintenancePolicy.parseWallpaperID(from: name) {
                        removedIDs.insert(wid)
                    }
                }
                self.thumbnails.evictFromMemory(removedIDs)
                if !silent {
                    if plan.reclaimedBytes > 0 {
                        let sizeText = ByteCountFormatter.string(fromByteCount: plan.reclaimedBytes, countStyle: .file)
                        self.scheduleToast(L10n.t("缓存已清理，释放 %@", sizeText))
                    } else {
                        self.scheduleToast(L10n.t("缓存空间正常，无需清理"), kind: .info)
                    }
                }
                completion?(plan)
            }
        )
        return true
    }

    @discardableResult
    func cleanThumbnailCacheManually(completion: @escaping @MainActor (CacheMaintenancePolicy.Plan) -> Void = { _ in }) -> Bool {
        maintainThumbnailCache(silent: false, forceBypassCooldown: true, completion: completion)
    }

    func clearThumbnailCache(completion: (@MainActor @Sendable () -> Void)? = nil) {
        ImageLoader.clearCache()
        thumbnails.removeAll(clearDisk: true) { [weak self] in
            self?.scheduleToast(L10n.t("toast.cacheCleared"))
            completion?()
        }
    }

    func resetAllData() {
        guard !isImporting else {
            scheduleToast(L10n.t("请等待导入完成后再清空数据"), kind: .info)
            return
        }
        libraryGeneration += 1
        rescanWorkItem?.cancel()
        subscriptionSyncWorkItem?.cancel()
        pendingLibraryWork = LibraryWork()
        pendingSave?.cancel()
        Self.saveQueue.sync {}
        deferredNotice = nil
        dismissToast()
        libraryWatcher.stop()
        subscriptionWatcher.stop()
        windowManager.clearAll()
        if isRunning {
            systemDesktop.restoreOriginal()
            HotKeyManager.shared.unregisterAll()
            SpotlightIndexer.removeAll()
        }
        systemDesktop.clearCache()
        ImageLoader.clearCache()
        thumbnails.removeAll(clearDisk: true)
        do {
            if FileManager.default.fileExists(atPath: library.libraryURL.path) {
                try FileManager.default.removeItem(at: library.libraryURL)
            }
        } catch {
            library.ensureDirectories()
            watchLibraryDirectory()
            refreshSubscriptionWatchers()
            refreshDesktop()
            if isRunning { setupHotKeys() }
            rescanLibrary()
            scheduleToast(L10n.t("部分文件无法移除，请检查写入权限"), kind: .warning)
            return
        }
        library.ensureDirectories()
        stateStore.clearAll()
        var fresh = PersistedState()
        fresh.launchAtLogin = launchAtLogin
        fresh.hasCompletedOnboarding = hasCompletedOnboarding
        applyStateFields(fresh)
        isManuallyPaused = false
        lastAppliedScheduleSlot = nil
        libraryFilter = .all
        selectedWallpaperID = nil
        appRuleWallpaper = nil
        appRuleOverlaySignature = ""
        colorExtractionAttempted.removeAll()
        systemDesktop.stillFrameOffset = stillFrame
        if isRunning {
            applyStoredLanguage()
            updateSystemIntegration()
            startTimers()
            watchLibraryDirectory()
            refreshSubscriptionWatchers()
        }
        saveStateImmediately()
        scheduleToast(L10n.t("toast.resetDone"))
    }

    // MARK: - 系统集成
    private var hotKeyBindings: [HotKeyBinding] {
        [nextHotKey, pauseHotKey, randomHotKey, openMainHotKey, previousHotKey]
    }

    func hasDuplicateHotKeyBinding() -> Bool { Set(hotKeyBindings).count != hotKeyBindings.count }

    @discardableResult
    func setupHotKeys() -> Set<HotKeyBinding> {
        hotKeyConflict = false
        guard isRunning else { return [] }
        let manager = HotKeyManager.shared
        manager.unregisterAll()
        guard hotKeyEnabled else { return [] }
        let actions: [@MainActor () -> Void] = [
            { [weak self] in self?.rotateNow() },
            { [weak self] in self?.togglePause() },
            { [weak self] in self?.rotateRandom() },
            { [weak self] in self?.openMainWindowFromHotKey() },
            { [weak self] in self?.applyPreviousWallpaper() }
        ]
        var failures = Set<HotKeyBinding>()
        for (key, action) in zip(hotKeyBindings, actions) {
            if !manager.register(keyCode: key.keyCode, modifiers: key.modifiers, action: action) {
                failures.insert(key)
            }
        }
        hotKeyConflict = !failures.isEmpty
        if hotKeyConflict { scheduleToast(L10n.t("toast.hotkeyPartial"), kind: .warning) }
        return failures
    }

    private func changeHotKey(_ keyPath: ReferenceWritableKeyPath<AppState, HotKeyBinding>, to binding: HotKeyBinding) {
        let previous = self[keyPath: keyPath]
        guard binding != previous else { return }
        guard binding.isValid else {
            scheduleToast(L10n.t("快捷键须包含 ⌃、⌥ 或 ⌘"), kind: .warning)
            return
        }
        guard !hotKeyBindings.contains(binding) else {
            scheduleToast(L10n.t("快捷键已分配给其他操作"), kind: .warning)
            return
        }
        self[keyPath: keyPath] = binding
        // 其他键的既有冲突不能导致本次成功的修复也被回滚。
        if setupHotKeys().contains(binding) {
            self[keyPath: keyPath] = previous
            setupHotKeys()
            scheduleToast(L10n.t("toast.hotkeyOccupied"), kind: .warning)
            return
        }
        saveState()
    }

    func setNextHotKey(_ binding: HotKeyBinding) { changeHotKey(\.nextHotKey, to: binding) }
    func setPauseHotKey(_ binding: HotKeyBinding) { changeHotKey(\.pauseHotKey, to: binding) }
    func setRandomHotKey(_ binding: HotKeyBinding) { changeHotKey(\.randomHotKey, to: binding) }
    func setOpenMainHotKey(_ binding: HotKeyBinding) { changeHotKey(\.openMainHotKey, to: binding) }
    func setPreviousHotKey(_ binding: HotKeyBinding) { changeHotKey(\.previousHotKey, to: binding) }

    func resetHotKeys() {
        nextHotKey = .nextDefault
        pauseHotKey = .pauseDefault
        randomHotKey = .randomDefault
        openMainHotKey = .openMainDefault
        previousHotKey = .previousDefault
        setupHotKeys()
        saveState()
    }

    func openMainWindowFromHotKey() {
        onOpenMainWindow?()
    }

    func bindSystemMonitor() {
        systemMonitor.onFullscreenChanged = { [weak self] active in
            self?.isFullscreenAppActive = active
            self?.updateAppRuleOverride()
            self?.refreshDesktop()
        }
        systemMonitor.onBatteryChanged = { [weak self] onBattery in
            self?.powerSourceDidChange(onBattery: onBattery)
        }
        systemMonitor.start()
        isOnBattery = systemMonitor.isOnBattery
        isFullscreenAppActive = systemMonitor.isFullscreenAppActive
    }

    func powerSourceDidChange(onBattery: Bool) {
        let wasPaused = shouldPausePlayback
        isOnBattery = onBattery
        if wasPaused != shouldPausePlayback { refreshDesktop() }
    }

    func bindNotifications() {
        NotificationCenter.default.addObserver(
            forName: .screensDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.displays = DisplayInfo.current()
                if let focused = self.focusedDisplayID, !self.displays.contains(where: { $0.id == focused }) {
                    self.focusedDisplayID = self.displays.first?.id
                }
                // 未分配的屏幕保持系统桌面，不能因窗口焦点、分辨率变化而被重新填充。
                self.systemMonitor.refreshFullscreen()
                self.updateAppRuleOverride()
                self.refreshDesktop()
            }
        }

        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.updateAppRuleOverride()
                self?.refreshDesktop()
            }
        }

        let workspace = NSWorkspace.shared.notificationCenter
        let activateToken = workspace.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.updateAppRuleOverride()
            }
        }
        workspaceObservers.append(activateToken)

        // FSEvents 的观察根目录可能随外接卷卸载而失效。卷重新挂载时重建监听并核对目录。
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            let token = workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] notice in
                guard let volume = (notice.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL)?.standardizedFileURL.path else { return }
                Task { @MainActor in
                    guard let self, self.folderSubscriptions.contains(where: {
                        $0.isEnabled && ($0.path == volume || $0.path.hasPrefix(volume + "/"))
                    }) else { return }
                    self.libraryGeneration += 1
                    self.refreshSubscriptionWatchers()
                    self.scheduleSubscriptionSync()
                }
            }
            workspaceObservers.append(token)
        }

        for name in [
            NSWorkspace.sessionDidResignActiveNotification,
            NSWorkspace.sessionDidBecomeActiveNotification,
            NSWorkspace.didWakeNotification,
            NSWorkspace.screensDidWakeNotification,
            NSWorkspace.willSleepNotification,
            NSWorkspace.screensDidSleepNotification
        ] {
            let token = workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    switch name {
                    case NSWorkspace.sessionDidResignActiveNotification: self.isSessionInactive = true
                    case NSWorkspace.sessionDidBecomeActiveNotification: self.isSessionInactive = false
                    case NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification: self.isSleeping = true
                    case NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification: self.isSleeping = false
                    default: break
                    }
                    self.refreshLockState()
                    self.resumeOrSuspendTimers()
                    self.refreshDesktop()
                }
            }
            workspaceObservers.append(token)
        }

        // 锁屏 / 解锁的分布式通知：锁屏时暂停动态壁纸，解锁后恢复
        let distributed = DistributedNotificationCenter.default()
        for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] {
            let token = distributed.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.refreshLockState(locked: name == "com.apple.screenIsLocked")
                    self?.refreshDesktop()
                }
            }
            distributedObservers.append(token)
        }

        // 系统外观（浅色/深色）变化时刷新外观壁纸
        let themeObserver = distributed.addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.setSystemDark(AppState.detectDarkAppearance())
            }
        }
        distributedObservers.append(themeObserver)
        for name in [NSNotification.Name.NSSystemTimeZoneDidChange, NSNotification.Name.NSSystemClockDidChange] {
            let token = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.processClockChange() }
            }
            clockObservers.append(token)
        }
    }

    func resumeOrSuspendTimers() {
        if isSleeping || isSessionInactive {
            refreshRotationTimer()
            refreshScheduleTimer()
        } else {
            processClockChange()
            systemMonitor.refreshFullscreen()
        }
    }

    static func detectDarkAppearance() -> Bool {
        NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    func refreshLockState(locked explicitValue: Bool? = nil) {
        let locked = explicitValue ?? AppState.currentScreenLocked()
        guard locked != isScreenLocked else { return }
        isScreenLocked = locked
        applyLockScreenWallpaper(locked: locked)
        if !locked { processClockChange() }
    }

    func applyLockScreenWallpaper(locked: Bool) {
        guard isRunning, keepWallpaperOnQuit else { return }
        if locked, let item = wallpaper(id: lockWallpaperID) {
            systemDesktop.applyLockOverride(wallpaper: item)
        } else {
            systemDesktop.clearLockOverride(plan: currentDesktopPlan())
        }
    }

    func updateSystemIntegration() {
        if showDockIcon {
            NSApp.setActivationPolicy(.regular)
        } else {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    func activateApp() {
        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    // MARK: - 轻提示
    func scheduleToast(_ message: String, kind: ToastKind = .success, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        // 后台扫描、计划切换和保存提示不能让正在显示的撤销操作提前失效。
        if toastAction != nil, action == nil {
            if deferredNotice?.kind != .warning || kind == .warning {
                deferredNotice = (message, kind)
            }
            return
        }
        deferredNotice = nil
        toastKind = kind
        toastMessage = message
        toastActionTitle = actionTitle
        toastAction = action
        toastWorkItem?.cancel()
        let duration: TimeInterval = actionTitle != nil ? 7 : (kind == .warning ? 4.5 : 2.6)
        let work = DispatchWorkItem { [weak self] in self?.dismissToast() }
        toastWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    func dismissToast() {
        toastWorkItem?.cancel()
        toastWorkItem = nil
        toastMessage = nil
        toastActionTitle = nil
        toastAction = nil
        if let next = deferredNotice {
            deferredNotice = nil
            scheduleToast(next.message, kind: next.kind)
        }
    }

    func performToastAction() {
        let action = toastAction
        deferredNotice = nil
        dismissToast()
        action?()
    }
}
