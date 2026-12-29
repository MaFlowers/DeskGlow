import AppKit
import AVFoundation
import Carbon.HIToolbox
import Combine
import CoreGraphics
import SwiftUI

// MARK: - 按应用切换规则、文件夹订阅与场景

@MainActor
extension AppState {
    func currentAppRuleOverlay() -> [String: Wallpaper] {
        guard !appRules.isEmpty, isRunning else { return [:] }
        let frontBundle = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        guard let frontBundle, !ignoredAppBundleIDs.contains(frontBundle) else { return [:] }
        let hour = Calendar.current.component(.hour, from: Date())
        let rules = AppWallpaperRules.matchingRules(
            for: frontBundle,
            rules: appRules,
            isFullscreen: isFullscreenAppActive,
            hour: hour
        )
        return AppWallpaperRules.overlay(
            for: rules,
            wallpapers: wallpapers,
            allDisplayIDs: displays.map { $0.id }
        )
    }

    func refreshSubscriptionWatchers() {
        guard isRunning else { return }
        subscriptionWatcher.watch(folderSubscriptions.filter(\.isEnabled).map(\.url)) { [weak self] in
            self?.scheduleSubscriptionSync()
        }
    }

    func scheduleSubscriptionSync() {
        subscriptionSyncWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.syncFolderSubscriptions()
        }
        subscriptionSyncWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: work)
    }

    func setIgnoredApps(_ bundleIDs: [String]) {
        ignoredAppBundleIDs = Set(bundleIDs.filter { !$0.isEmpty }).sorted()
        saveState()
        refreshScheduleTimer()
        updateAppRuleOverride()
    }

    // MARK: - 按应用自动切换
    func addAppRule(
        bundleID: String,
        appName: String,
        wallpaperID: UUID,
        targetDisplayID: String? = nil,
        onlyWhenFullscreen: Bool = false,
        activeHourStart: Int? = nil,
        activeHourEnd: Int? = nil
    ) {
        guard !bundleID.isEmpty, wallpaperIndex[wallpaperID] != nil else { return }
        appRules.removeAll {
            $0.bundleID == bundleID && $0.targetDisplayID == targetDisplayID &&
            $0.onlyWhenFullscreen == onlyWhenFullscreen && $0.activeHourStart == activeHourStart &&
            $0.activeHourEnd == activeHourEnd
        }
        appRules.append(AppWallpaperRule(
            bundleID: bundleID,
            appName: appName,
            wallpaperID: wallpaperID,
            targetDisplayID: targetDisplayID,
            onlyWhenFullscreen: onlyWhenFullscreen,
            activeHourStart: activeHourStart,
            activeHourEnd: activeHourEnd
        ))
        saveState()
        refreshScheduleTimer()
        updateAppRuleOverride()
    }

    func removeAppRule(_ id: UUID) {
        appRules.removeAll { $0.id == id }
        saveState()
        refreshScheduleTimer()
        updateAppRuleOverride()
    }

    func setAppRuleEnabled(_ id: UUID, enabled: Bool) {
        guard let index = appRules.firstIndex(where: { $0.id == id }) else { return }
        appRules[index].isEnabled = enabled
        saveState()
        refreshScheduleTimer()
        updateAppRuleOverride()
    }

    func updateAppRuleOverride() {
        let overlay = currentAppRuleOverlay()
        // 用「显示器 → 壁纸」签名判断是否真的变化，避免仅数量相同但内容不同时漏刷新
        let signature = overlay
            .map { "\($0.key)=\($0.value.id.uuidString)" }
            .sorted()
            .joined(separator: "|")
        guard signature != appRuleOverlaySignature else { return }
        appRuleOverlaySignature = signature
        appRuleWallpaper = overlay.values.first
        refreshDesktop()
    }

    // MARK: - 文件夹订阅
    func addFolderSubscription(_ url: URL) {
        guard url.isFileURL, let folder = library.subscriptionFolder(path: url.path),
              (try? folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else {
            scheduleToast(L10n.t("请选择壁纸库以外的文件夹"), kind: .info)
            return
        }
        let path = folder.path
        guard !folderSubscriptions.contains(where: { $0.path == path }) else {
            scheduleToast(L10n.t("这个文件夹已经订阅过了"), kind: .info)
            return
        }
        folderSubscriptions.append(FolderSubscription(path: path))
        saveState()
        refreshSubscriptionWatchers()
        syncFolderSubscriptions(force: true)
    }

    func removeFolderSubscription(_ id: UUID) {
        folderSubscriptions.removeAll { $0.id == id }
        saveState()
        refreshSubscriptionWatchers()
        syncFolderSubscriptions(force: true)
    }

    func setFolderSubscriptionEnabled(_ id: UUID, enabled: Bool) {
        guard let index = folderSubscriptions.firstIndex(where: { $0.id == id }) else { return }
        folderSubscriptions[index].isEnabled = enabled
        saveState()
        refreshSubscriptionWatchers()
        syncFolderSubscriptions(force: true)
    }

    func syncFolderSubscriptions(force: Bool = false) {
        if force { libraryGeneration += 1 }
        guard force || folderSubscriptions.contains(where: \.isEnabled) else { return }
        requestLibraryWork(subscriptions: true, report: force)
    }

    @discardableResult
    func saveScene(named name: String) -> WallpaperScene {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? L10n.t("场景 %@", String(scenes.count + 1)) : trimmed
        let scene = WallpaperScene(
            name: finalName,
            currentWallpaperID: currentWallpaperID,
            displayMode: displayMode,
            perScreenAssignments: perScreenAssignments,
            followMainDisplays: followMainDisplays,
            rotationEnabled: rotationEnabled,
            rotationInterval: rotationInterval,
            rotationOrder: rotationOrder,
            rotationPlaylistID: rotationPlaylistID,
            scheduleEnabled: scheduleEnabled,
            scheduleWallpapers: scheduleWallpapers,
            schedulePlaylists: schedulePlaylists,
            scheduleStartHours: scheduleStartHours,
            collageEnabled: collageEnabled,
            collageWallpaperIDs: collageWallpaperIDs,
            fillMode: fillMode,
            fillFocus: fillFocus,
            adjustment: adjustment.normalized
        )
        scenes.append(scene)
        currentSceneID = scene.id
        saveState()
        return scene
    }

    func applyScene(_ id: UUID) {
        guard let scene = scenes.first(where: { $0.id == id }) else { return }
        currentSceneID = id
        displayMode = scene.displayMode
        perScreenAssignments = scene.perScreenAssignments.filter { wallpaper(id: $0.value) != nil }
        followMainDisplays = scene.followMainDisplays
        if let main = mainDisplayID { followMainDisplays.remove(main) }
        currentWallpaperID = wallpaper(id: scene.currentWallpaperID)?.id
        appearanceOverrideSuspended = !appearanceWallpaper.isEmpty
        // 恢复场景中的轮换设置
        rotationEnabled = scene.rotationEnabled
        rotationInterval = scene.rotationInterval
        rotationOrder = scene.rotationOrder
        rotationPlaylistID = scene.rotationPlaylistID
        // 恢复时间段切换、拼贴与填充设置
        scheduleEnabled = scene.scheduleEnabled
        scheduleWallpapers = scene.scheduleWallpapers
        schedulePlaylists = scene.schedulePlaylists
        scheduleStartHours = scene.scheduleStartHours
        collageWallpaperIDs = Array(scene.collageWallpaperIDs.prefix(4))
        collageEnabled = scene.collageEnabled && !collageWallpaperIDs.isEmpty
        fillMode = scene.fillMode
        fillFocus = scene.fillFocus
        adjustment = scene.adjustment.normalized
        lastAppliedScheduleSlot = nil
        restartRotationClock()
        applyScheduleIfNeeded()
        refreshScheduleTimer()
        refreshDesktop()
        saveState()
        scheduleToast(L10n.t("toast.sceneApplied", scene.name))
    }

    func renameScene(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = scenes.firstIndex(where: { $0.id == id }) else { return }
        scenes[index].name = trimmed
        saveState()
    }

    func deleteScene(_ id: UUID) {
        scenes.removeAll { $0.id == id }
        if currentSceneID == id { currentSceneID = nil }
        saveState()
    }

    func updateScene(_ id: UUID) {
        guard let index = scenes.firstIndex(where: { $0.id == id }) else { return }
        scenes[index].currentWallpaperID = currentWallpaperID
        scenes[index].displayMode = displayMode
        scenes[index].perScreenAssignments = perScreenAssignments
        scenes[index].followMainDisplays = followMainDisplays
        scenes[index].rotationEnabled = rotationEnabled
        scenes[index].rotationInterval = rotationInterval
        scenes[index].rotationOrder = rotationOrder
        scenes[index].rotationPlaylistID = rotationPlaylistID
        scenes[index].scheduleEnabled = scheduleEnabled
        scenes[index].scheduleWallpapers = scheduleWallpapers
        scenes[index].schedulePlaylists = schedulePlaylists
        scenes[index].scheduleStartHours = scheduleStartHours
        scenes[index].collageEnabled = collageEnabled
        scenes[index].collageWallpaperIDs = collageWallpaperIDs
        scenes[index].fillMode = fillMode
        scenes[index].fillFocus = fillFocus
        scenes[index].adjustment = adjustment.normalized
        currentSceneID = id
        saveState()
        scheduleToast(L10n.t("已用当前配置更新场景「%@」", String(scenes[index].name)))
    }
}
