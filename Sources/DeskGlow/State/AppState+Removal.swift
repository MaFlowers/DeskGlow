import AppKit

@MainActor
extension AppState {
    private struct RemovedItem {
        var index: Int
        var wallpaper: Wallpaper
        var stagedFile: WallpaperLibrary.Removal?
    }

    /// 按原下标合并已恢复项，让批量撤销只遍历一次保留的数组。
    private func mergingRestored<T>(_ current: [T], additions: [(Int, T)]) -> [T] {
        guard !additions.isEmpty else { return current }
        var result: [T] = []
        result.reserveCapacity(current.count + additions.count)
        var cursor = 0
        for (target, value) in additions {
            let end = min(current.count, cursor + max(0, target - result.count))
            result.append(contentsOf: current[cursor..<end])
            result.append(value)
            cursor = end
        }
        result.append(contentsOf: current[cursor...])
        return result
    }

    func removeReferenceOnly(_ wallpaper: Wallpaper) {
        removeFromLibrary([wallpaper], deleteFiles: false)
    }

    func removeFromLibrary(_ wallpaper: Wallpaper) {
        removeFromLibrary([wallpaper])
    }

    func removeFromLibrary(_ items: [Wallpaper], deleteFiles: Bool = true) {
        let requested = Set(items.map(\.id))
        guard !requested.isEmpty else { return }
        let previous = snapshot()
        let oldSelection = selectedWallpaperID
        var removed: [RemovedItem] = []
        var skipped = 0
        var exclusions = excludedSources
        for (index, item) in wallpapers.enumerated() where requested.contains(item.id) {
            var staged: WallpaperLibrary.Removal?
            if deleteFiles, case .library = item.source {
                if FileManager.default.fileExists(atPath: item.url.path) {
                    do {
                        staged = try library.stageRemoval(item)
                    } catch {
                        skipped += 1
                        continue
                    }
                }
            } else {
                // 订阅或健康检查中仅移除记录；下次扫描不能立刻把它加回来。
                exclusions.insert(item.source)
            }
            removed.append(RemovedItem(index: index, wallpaper: item, stagedFile: staged))
        }
        guard !removed.isEmpty else {
            if skipped > 0 { scheduleToast(L10n.t("无法移除文件，请检查写入权限"), kind: .warning) }
            return
        }

        libraryGeneration += 1
        let ids = Set(removed.map(\.wallpaper.id))
        excludedSources = exclusions
        wallpapers.removeAll { ids.contains($0.id) }
        pruneDanglingReferences()
        thumbnails.remove(ids)
        systemDesktop.removeStills(for: ids)
        if isRunning { SpotlightIndexer.remove(ids: ids) }
        updateAppRuleOverride()
        saveState()
        refreshDesktop()

        var message = removed.count == 1
            ? L10n.t("toast.removed", removed[0].wallpaper.shortName)
            : L10n.t("已移除 %@ 张壁纸", String(removed.count))
        if skipped > 0 { message += " · " + L10n.t("%@ 张未能移除", String(skipped)) }
        scheduleToast(message, actionTitle: L10n.t("toast.undo")) { [weak self] in
            self?.undoRemoval(removed, previous: previous, oldSelection: oldSelection)
        }
    }

    private func undoRemoval(_ removed: [RemovedItem], previous: PersistedState, oldSelection: UUID?) {
        var recovered: [(Int, Wallpaper)] = []
        var failures = 0
        var exclusions = excludedSources
        var sources = Set(wallpapers.map(\.source))
        var recoveryURL: URL?
        for entry in removed where wallpaperIndex[entry.wallpaper.id] == nil {
            var item = entry.wallpaper
            if let file = entry.stagedFile {
                do {
                    item = try library.restore(file, for: item)
                } catch {
                    recoveryURL = file.url
                    failures += 1
                    continue
                }
            }
            guard sources.insert(item.source).inserted else { continue }
            exclusions.remove(item.source)
            recovered.append((entry.index, item))
        }

        let restored = recovered.map { $0.1 }
        if !restored.isEmpty {
            libraryGeneration += 1
            excludedSources = exclusions
            wallpapers = mergingRestored(wallpapers, additions: recovered)
            let ids = Set(restored.map(\.id))
            // 只补回本次被删除的引用，保留撤销前新建的列表、桌面切换和其他编辑。
            restoreReferences(from: previous, ids: ids)
            if selectedWallpaperID == nil, let oldSelection, ids.contains(oldSelection) { selectedWallpaperID = oldSelection }
            if isRunning { SpotlightIndexer.index(restored) }
            updateAppRuleOverride()
            saveState()
            refreshDesktop()
        }
        if let url = recoveryURL {
            scheduleToast(L10n.t("%@ 个文件未能恢复，已保留副本", String(failures)), kind: .warning, actionTitle: L10n.t("在访达中显示")) {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
        } else {
            scheduleToast(L10n.t("已恢复 %@ 张壁纸", String(restored.count)))
        }
    }

    private func restoreReferences(from old: PersistedState, ids: Set<UUID>) {
        func restoring(_ value: UUID?, from original: UUID?) -> UUID? {
            guard value == nil, let original, ids.contains(original) else { return value }
            return original
        }
        func restoringOrder(_ current: [UUID], from original: [UUID]) -> [UUID] {
            let existing = Set(current)
            let additions: [(Int, UUID)] = original.enumerated().compactMap { index, id in
                ids.contains(id) && !existing.contains(id) ? (index, id) : nil
            }
            return mergingRestored(current, additions: additions)
        }
        favorites.formUnion(ids.intersection(old.favorites))
        currentWallpaperID = restoring(currentWallpaperID, from: old.currentWallpaperID)
        previousWallpaperID = restoring(previousWallpaperID, from: old.previousWallpaperID)
        lockWallpaperID = restoring(lockWallpaperID, from: old.lockWallpaperID)
        appearanceWallpaper.lightID = restoring(appearanceWallpaper.lightID, from: old.appearanceWallpaper.lightID)
        appearanceWallpaper.darkID = restoring(appearanceWallpaper.darkID, from: old.appearanceWallpaper.darkID)
        perScreenAssignments.merge(old.perScreenAssignments.filter { ids.contains($0.value) }) { current, _ in current }
        scheduleWallpapers.merge(old.scheduleWallpapers.filter { ids.contains($0.value) }) { current, _ in current }
        recentWallpaperIDs = Array(restoringOrder(recentWallpaperIDs, from: old.recentWallpaperIDs).prefix(WallpaperRules.recentLimit))
        let restoreCollage = collageWallpaperIDs.isEmpty && old.collageEnabled && old.collageWallpaperIDs.contains(where: ids.contains)
        collageWallpaperIDs = Array(restoringOrder(collageWallpaperIDs, from: old.collageWallpaperIDs).prefix(4))
        if restoreCollage { collageEnabled = true; refreshRotationTimer() }
        usageStats.merge(old.usageStats.filter { ids.contains($0.key) }) { current, _ in current }
        let savedLists = Dictionary(old.playlists.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        if !playlists.isEmpty {
            playlists = playlists.map { current in
                guard let list = savedLists[current.id] else { return current }
                var copy = current
                copy.wallpaperIDs = restoringOrder(current.wallpaperIDs, from: list.wallpaperIDs)
                return copy
            }
        }
        let savedScenes = Dictionary(old.scenes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var updatedScenes = scenes
        for index in scenes.indices {
            var scene = scenes[index]
            guard let saved = savedScenes[scene.id] else { continue }
            scene.currentWallpaperID = restoring(scene.currentWallpaperID, from: saved.currentWallpaperID)
            scene.perScreenAssignments.merge(saved.perScreenAssignments.filter { ids.contains($0.value) }) { current, _ in current }
            scene.scheduleWallpapers.merge(saved.scheduleWallpapers.filter { ids.contains($0.value) }) { current, _ in current }
            scene.collageWallpaperIDs = Array(restoringOrder(scene.collageWallpaperIDs, from: saved.collageWallpaperIDs).prefix(4))
            if saved.collageEnabled && !scene.collageWallpaperIDs.isEmpty { scene.collageEnabled = true }
            updatedScenes[index] = scene
        }
        if !scenes.isEmpty { scenes = updatedScenes }
        let rules = old.appRules.enumerated().filter { ids.contains($0.element.wallpaperID) }
        if !rules.isEmpty { appRules = mergingRestored(appRules, additions: rules) }
        let tasks = old.scheduledTasks.enumerated().filter { $0.element.wallpaperID.map(ids.contains) == true }
        if !tasks.isEmpty {
            scheduledTasks = mergingRestored(scheduledTasks, additions: tasks)
            for (_, task) in tasks { lastTaskTrigger[task.id] = old.lastTaskTriggers[task.id] }
        }
        refreshScheduleTimer()
    }
}
