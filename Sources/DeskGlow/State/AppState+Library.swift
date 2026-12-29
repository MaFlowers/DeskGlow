import AppKit
import AVFoundation
import Carbon.HIToolbox
import Combine
import CoreGraphics
import SwiftUI

// MARK: - 壁纸库、元数据、筛选、标签与文件维护

@MainActor
extension AppState {
    // MARK: - 派生数据
    var currentWallpaper: Wallpaper? {
        guard let currentWallpaperID else { return nil }
        return wallpaperIndex[currentWallpaperID]
    }

    /// 所有显示器相同和跨屏模式下的实际壁纸。手动应用之后，外观规则留到下次切换外观再执行。
    var resolvedGlobalWallpaper: Wallpaper? {
        guard !appearanceOverrideSuspended, !appearanceWallpaper.isEmpty else { return currentWallpaper }
        let light = wallpaper(id: appearanceWallpaper.lightID)
        let dark = wallpaper(id: appearanceWallpaper.darkID)
        return (isSystemDark ? dark ?? light : light ?? dark) ?? currentWallpaper
    }

    var featuredWallpaper: Wallpaper? {
        if collageEnabled, let first = collageWallpaperIDs.lazy.compactMap({ self.wallpaper(id: $0) }).first { return first }
        if let main = mainDisplayID, let item = playingWallpaperForDisplay(main) { return item }
        if displayMode != .custom { return resolvedGlobalWallpaper }
        return displays.lazy.compactMap { self.playingWallpaperForDisplay($0.id) }.first
    }

    var activeWallpapers: [Wallpaper] {
        var seen = Set<UUID>()
        if collageEnabled {
            let items = collageWallpaperIDs.prefix(4).compactMap { wallpaper(id: $0) }.filter { seen.insert($0.id).inserted }
            if !items.isEmpty { return items }
        }
        if displays.isEmpty && displayMode != .custom { return [resolvedGlobalWallpaper].compactMap { $0 } }
        return displays.compactMap { playingWallpaperForDisplay($0.id) }.filter { seen.insert($0.id).inserted }
    }

    func wallpaper(id: UUID?) -> Wallpaper? {
        guard let id else { return nil }
        return wallpaperIndex[id]
    }

    func renameWallpaper(_ wallpaper: Wallpaper, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = wallpapers.firstIndex(where: { $0.id == wallpaper.id }) else { return }

        var item = wallpapers[index]
        if case .external = item.source {
            // 订阅文件仅改变应用中的显示名称。
            item.name = trimmed
            libraryGeneration += 1
            wallpapers[index] = item
            if isRunning { SpotlightIndexer.index([item]) }
            saveState()
            return
        }
        guard let oldURL = library.managedFile(for: item), !trimmed.hasPrefix("."), !trimmed.contains("\0") else {
            scheduleToast(L10n.t("toast.renameFailed"), kind: .warning)
            return
        }
        let folder = oldURL.deletingLastPathComponent()
        let sanitized = trimmed.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        let newURL = folder.appendingPathComponent(sanitized).appendingPathExtension(oldURL.pathExtension)

        if newURL.path != oldURL.path {
            if FileManager.default.fileExists(atPath: newURL.path) {
                scheduleToast(L10n.t("toast.renameExists"), kind: .warning)
                return
            }
            do {
                try FileManager.default.moveItem(at: oldURL, to: newURL)
            } catch {
                Log.library.error("重命名壁纸文件失败 from=\(oldURL.lastPathComponent, privacy: .public) to=\(newURL.lastPathComponent, privacy: .public) error=\(error.localizedDescription, privacy: .public)")
                scheduleToast(L10n.t("toast.renameFailed"), kind: .warning)
                return
            }
        }

        libraryGeneration += 1
        item.name = sanitized
        item.url = newURL
        item.source = .library(relativePath: library.relativePath(of: newURL, in: library.libraryURL))
        excludedSources.remove(item.source)
        wallpapers[index] = item
        if isRunning { SpotlightIndexer.index([item]) }
        saveState()
        refreshDesktop()
    }

    var folders: [String] { catalog.folders }
    var allTags: [String] { catalog.tags }
    var imageCount: Int { catalog.imageCount }
    var videoCount: Int { wallpapers.count - imageCount }

    /// 避免把仍被场景、拼贴、日程、外观或锁屏使用的壁纸标成“未使用”。
    var referencedWallpaperIDs: Set<UUID> {
        var ids = WallpaperRules.referencedIDs(
            favorites: favorites, playlists: playlists, currentWallpaperID: currentWallpaperID,
            perScreenAssignments: perScreenAssignments, scheduleWallpapers: scheduleWallpapers, appRules: appRules
        )
        ids.formUnion(collageWallpaperIDs)
        ids.formUnion([lockWallpaperID, appearanceWallpaper.lightID, appearanceWallpaper.darkID].compactMap { $0 })
        ids.formUnion(scheduledTasks.compactMap(\.wallpaperID))
        for scene in scenes {
            if let id = scene.currentWallpaperID { ids.insert(id) }
            ids.formUnion(scene.perScreenAssignments.values)
            ids.formUnion(scene.scheduleWallpapers.values)
            ids.formUnion(scene.collageWallpaperIDs)
        }
        return ids
    }

    var unusedWallpaperCount: Int {
        wallpapers.count - referencedWallpaperIDs.reduce(0) { $0 + (wallpaperIndex[$1] == nil ? 0 : 1) }
    }

    func filteredWallpapers(filter: LibraryFilter? = nil, query: String = "", aspect: LibraryAspectFilter = .all,
                            sort: LibrarySort = .nameAscending) -> [Wallpaper] {
        let active = filter ?? libraryFilter
        return catalog.results(for: LibraryCatalog.Request(
            filter: active, query: query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
            aspect: aspect, sort: sort,
            favorites: active == .favorites || sort == .favoritesFirst ? favorites : [],
            recent: active == .recent ? recentWallpaperIDs : [],
            referenced: active == .unused ? referencedWallpaperIDs : [],
            language: appLanguage
        ))
    }

    func isFavorite(_ id: UUID) -> Bool {
        favorites.contains(id)
    }

    func openLibraryFolderInFinder() {
        NSWorkspace.shared.open(library.libraryURL)
    }

    func revealInFinder(_ wallpaper: Wallpaper) {
        NSWorkspace.shared.activateFileViewerSelecting([wallpaper.url])
    }

    // MARK: - 导入与壁纸库
    func importFromPanel() {
        let panel = NSOpenPanel()
        panel.title = L10n.t("导入壁纸")
        panel.message = L10n.t("选择图片、视频，或者包含壁纸的文件夹")
        panel.prompt = L10n.t("导入")
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.image, .movie, .mpeg4Movie, .quickTimeMovie]
        panel.allowsOtherFileTypes = true

        if panel.runModal() == .OK {
            importURLs(panel.urls)
        }
    }

    func importFromPasteboard() {
        let pb = NSPasteboard.general
        // 优先处理文件 URL
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            importURLs(urls)
            return
        }
        guard let image = NSImage(pasteboard: pb),
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let data = rep.representation(using: .png, properties: [:]) else {
            scheduleToast(L10n.t("toast.clipboardEmpty"), kind: .warning)
            return
        }
        let name = L10n.t("剪贴板 %@.png", String(Int(Date().timeIntervalSince1970)))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("DeskGlow-" + UUID().uuidString)
        let temp = directory.appendingPathComponent(name)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: temp)
        } catch {
            Log.library.error("写入剪贴板临时图片失败 error=\(error.localizedDescription, privacy: .public)")
            try? FileManager.default.removeItem(at: directory)
            scheduleToast(L10n.t("toast.clipboardFailed"), kind: .warning)
            return
        }
        importURLs([temp], cleanupDirectory: directory)
    }

    func runHealthCheck(completion: @escaping @MainActor (LibraryHealth.Report) -> Void) {
        let items = wallpapers
        scheduleToast(L10n.t("正在检查壁纸库…"), kind: .info)
        Task.detached(priority: .userInitiated) {
            let report = await LibraryHealth.inspect(
                wallpapers: items,
                maxImageBytes: Int64(ImageLoader.maxFileBytes),
                decodeProbe: { item in
                    switch item.kind {
                    case .image:
                        return ImageLoader.loadResult(url: item.url, maxPixel: 256).image != nil
                    case .video:
                        return ThumbnailProvider.videoFrameSync(url: item.url, maxPixel: 256) != nil
                    }
                }
            )
            await MainActor.run {
                completion(report)
            }
        }
    }

    func pruneDanglingReferences() {
        let valid = Set(wallpapers.map { $0.id })
        favorites = favorites.intersection(valid)
        brokenWallpaperIDs = brokenWallpaperIDs.intersection(valid)
        if let current = currentWallpaperID, !valid.contains(current) {
            currentWallpaperID = nil
        }
        perScreenAssignments = perScreenAssignments.filter { valid.contains($0.value) }
        if let main = mainDisplayID {
            followMainDisplays.remove(main)
        }
        for index in playlists.indices {
            playlists[index].wallpaperIDs.removeAll { !valid.contains($0) }
        }
        for (slot, value) in scheduleWallpapers where !valid.contains(value) {
            scheduleWallpapers.removeValue(forKey: slot)
        }
        if let selected = selectedWallpaperID, !valid.contains(selected) {
            selectedWallpaperID = nil
        }
        recentWallpaperIDs.removeAll { !valid.contains($0) }
        appRules.removeAll { !valid.contains($0.wallpaperID) }
        if let lock = lockWallpaperID, !valid.contains(lock) {
            lockWallpaperID = nil
        }
        let validPlaylistIDs = Set(playlists.map { $0.id })
        if let id = rotationPlaylistID, !validPlaylistIDs.contains(id) { rotationPlaylistID = nil }
        if let id = currentSceneID, !scenes.contains(where: { $0.id == id }) { currentSceneID = nil }
        for (key, value) in perDisplayRotationPlaylist where !validPlaylistIDs.contains(value) {
            perDisplayRotationPlaylist.removeValue(forKey: key)
        }
        for (slot, value) in schedulePlaylists where !validPlaylistIDs.contains(value) {
            schedulePlaylists.removeValue(forKey: slot)
        }
        if let weekend = weekendPlaylistID, !validPlaylistIDs.contains(weekend) {
            weekendPlaylistID = nil
        }
        if let video = videoPlaylistID, !validPlaylistIDs.contains(video) {
            videoPlaylistID = nil
            videoPlaylistEnabled = false
        }
        for index in scenes.indices {
            if let playlistID = scenes[index].rotationPlaylistID, !validPlaylistIDs.contains(playlistID) {
                scenes[index].rotationPlaylistID = nil
            }
        }
        for index in scenes.indices {
            scenes[index].perScreenAssignments = scenes[index].perScreenAssignments.filter { valid.contains($0.value) }
            if let current = scenes[index].currentWallpaperID, !valid.contains(current) {
                scenes[index].currentWallpaperID = nil
            }
            scenes[index].collageWallpaperIDs = scenes[index].collageWallpaperIDs.filter { valid.contains($0) }
            scenes[index].scheduleWallpapers = scenes[index].scheduleWallpapers.filter { valid.contains($0.value) }
            scenes[index].schedulePlaylists = scenes[index].schedulePlaylists.filter { validPlaylistIDs.contains($0.value) }
        }
        scheduledTasks.removeAll { task in
            task.wallpaperID.map { !valid.contains($0) } == true ||
            task.playlistID.map { !validPlaylistIDs.contains($0) } == true
        }
        let validTaskIDs = Set(scheduledTasks.map { $0.id })
        lastTaskTrigger = lastTaskTrigger.filter { validTaskIDs.contains($0.key) }
        var slots = Set<UUID>()
        collageWallpaperIDs = Array(collageWallpaperIDs.filter { valid.contains($0) && slots.insert($0).inserted }.prefix(4))
        if collageEnabled && collageWallpaperIDs.isEmpty {
            collageEnabled = false
            refreshRotationTimer()
        }
        if isLoaded { refreshScheduleTimer() }
        if let previous = previousWallpaperID, !valid.contains(previous) {
            previousWallpaperID = nil
        }
        if let light = appearanceWallpaper.lightID, !valid.contains(light) { appearanceWallpaper.lightID = nil }
        if let dark = appearanceWallpaper.darkID, !valid.contains(dark) { appearanceWallpaper.darkID = nil }
        usageStats = usageStats.filter { valid.contains($0.key) }
        smartFocusCache = smartFocusCache.filter { valid.contains($0.key) }
        colorExtractionAttempted.formIntersection(valid)
        usageTrackingIDs.formIntersection(valid)
        if usageTrackingIDs.isEmpty { usageTrackingStart = nil }
    }

    // MARK: - 标签、评分与场景
    func setTags(_ tags: [String], for wallpaperID: UUID) {
        editMetadata(ids: [wallpaperID], indexForSearch: true) { $0.tags = WallpaperRules.normalizedTags(tags) }
    }

    func setRating(_ rating: Int, for wallpaperID: UUID) {
        setRating(rating, for: [wallpaperID])
    }

    func setNote(_ note: String, for wallpaperID: UUID) {
        editMetadata(ids: [wallpaperID], indexForSearch: true) { $0.note = String(note.prefix(200)) }
    }

    func setRating(_ rating: Int, for wallpaperIDs: [UUID]) {
        let clamped = min(5, max(0, rating))
        editMetadata(ids: Set(wallpaperIDs)) { $0.rating = clamped }
    }

    func updateTags(_ tags: [String], adding: Bool, to ids: Set<UUID>) {
        let normalized = WallpaperRules.normalizedTags(tags)
        let keys = Set(normalized.map { $0.lowercased() })
        guard !keys.isEmpty else { return }
        editMetadata(ids: ids, indexForSearch: true) { item in
            if adding { item.tags = WallpaperRules.normalizedTags(item.tags + normalized) }
            else { item.tags.removeAll { keys.contains($0.lowercased()) } }
        }
    }

    /// 每批只写回一次 @Published 数组，避免每修改一张就重建全库索引和刷新全部视图。
    func editMetadata(ids: Set<UUID>, indexForSearch: Bool = false, edit: (inout Wallpaper) -> Void) {
        guard !ids.isEmpty else { return }
        var result = wallpapers
        var changes: [Wallpaper] = []
        for index in result.indices where ids.contains(result[index].id) {
            let previous = result[index]
            edit(&result[index])
            if result[index] != previous { changes.append(result[index]) }
        }
        guard !changes.isEmpty else { return }
        wallpapers = result
        saveState()
        if indexForSearch && isRunning { SpotlightIndexer.index(changes) }
    }
}
