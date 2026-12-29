import Foundation

// MARK: - 导入和目录核对

@MainActor
extension AppState {
    struct LibraryWork {
        var local = false
        var subscriptions = false
        var initial = false
        var report = false
        var notice: String?
        var imports: [URL] = []
        var temporaryDirectories: [URL] = []
        var hasWork: Bool { local || subscriptions }
    }

    func importURLs(_ urls: [URL], cleanupDirectory: URL? = nil) {
        let files = urls.filter(\.isFileURL)
        guard !files.isEmpty else { return }
        isImporting = true
        pendingLibraryWork.imports.append(contentsOf: files)
        if let cleanupDirectory { pendingLibraryWork.temporaryDirectories.append(cleanupDirectory) }
        requestLibraryWork(local: true)
    }

    func rescanLibrary() {
        requestLibraryWork(local: true, subscriptions: !folderSubscriptions.isEmpty, report: true)
    }

    func watchLibraryDirectory() {
        guard isRunning else { return }
        libraryWatcher.watch([library.libraryURL]) { [weak self] in
            self?.rescanWorkItem?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.requestLibraryWork(local: true) }
            self?.rescanWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
        }
    }

    /// 所有扫描共享一个任务。期间的请求合并到下一轮，避免“最后一次回调”覆盖新导入或用户编辑。
    func requestLibraryWork(local: Bool = false, subscriptions: Bool = false, initial: Bool = false,
                            report: Bool = false, notice: String? = nil) {
        pendingLibraryWork.local = local || pendingLibraryWork.local
        pendingLibraryWork.subscriptions = subscriptions || pendingLibraryWork.subscriptions
        pendingLibraryWork.initial = initial || pendingLibraryWork.initial
        pendingLibraryWork.report = report || pendingLibraryWork.report
        pendingLibraryWork.notice = notice ?? pendingLibraryWork.notice
        guard libraryTask == nil else { return }
        isScanningLibrary = true
        libraryTask = Task { [weak self] in await self?.runLibraryWork() }
    }

    private func runLibraryWork() async {
        var imported = WallpaperLibrary.ImportResult()
        var hasImported = false
        while pendingLibraryWork.hasWork {
            let work = pendingLibraryWork
            pendingLibraryWork = LibraryWork()
            let library = self.library
            if !work.imports.isEmpty {
                let files = await Task.detached(priority: .userInitiated) {
                    defer {
                        for directory in work.temporaryDirectories {
                            try? FileManager.default.removeItem(at: directory)
                        }
                    }
                    return library.importItems(work.imports)
                }.value
                imported.append(files)
                hasImported = true
                // 再次显式导入可让之前仅移除引用的文件重新出现。
                for url in files.copied + files.skipped where !excludedSources.isEmpty {
                    excludedSources.remove(.library(relativePath: library.relativePath(of: url, in: library.libraryURL)))
                }
            }

            let generation = libraryGeneration
            let previous = wallpapers
            let subscriptions = folderSubscriptions
            let excluded = excludedSources
            let result = await Task.detached(priority: hasImported ? .userInitiated : .utility) {
                await library.scan(existing: previous, subscriptions: subscriptions, excluded: excluded,
                                   includeLibrary: work.local, includeSubscriptions: work.subscriptions)
            }.value
            guard generation == libraryGeneration else {
                // 扫描期间有重命名、删除、撤销或配置切换。只重扫目录，不重复复制文件。
                requestLibraryWork(local: work.local, subscriptions: work.subscriptions, initial: work.initial, report: work.report,
                                   notice: pendingLibraryWork.notice ?? work.notice)
                continue
            }
            let oldCount = wallpapers.count
            commitScan(result, initial: work.initial, replacingConfiguration: work.notice != nil)
            if let notice = work.notice {
                saveStateImmediately()
                scheduleToast(L10n.t(notice))
            } else if !hasImported && !work.initial && toastAction == nil {
                if work.report && result.inaccessibleFolders > 0 {
                    scheduleToast(L10n.t("有 %@ 个目录无法读取，已保留原记录", String(result.inaccessibleFolders)), kind: .warning)
                } else if wallpapers.count > oldCount {
                    scheduleToast(L10n.t("发现 %@ 张新壁纸", String(wallpapers.count - oldCount)))
                } else if work.report {
                    scheduleToast(L10n.t("已更新壁纸库，共 %@ 张", String(wallpapers.count)))
                }
            }
        }
        libraryTask = nil
        isScanningLibrary = false
        if hasImported {
            isImporting = false
            reportImport(imported)
        }
    }

    private func commitScan(_ result: WallpaperLibrary.ScanResult, initial: Bool, replacingConfiguration: Bool) {
        var items = result.items
        var changed: [Wallpaper] = []
        var invalidated = Set(wallpaperIndex.keys)
        for i in items.indices {
            let id = items[i].id
            guard let latest = wallpaperIndex[id] else {
                changed.append(items[i])
                continue
            }
            let sameFile = latest.fileModifiedAt == items[i].fileModifiedAt && latest.fileSize == items[i].fileSize
            // 旧版首次补齐修改时间时复用仍新鲜的磁盘缓存，读缓存时再核对文件时间。
            let migration = latest.fileModifiedAt == nil && items[i].fileModifiedAt != nil
                && latest.fileSize == items[i].fileSize && latest.pixelWidth == items[i].pixelWidth
                && latest.pixelHeight == items[i].pixelHeight && latest.duration == items[i].duration
            if sameFile || migration {
                if migration { thumbnails.invalidateMemory(id) }
                invalidated.remove(id)
                items[i].dominantColorHex = latest.dominantColorHex
                items[i].colorFamilyRaw = latest.colorFamilyRaw
            }
            items[i].tags = latest.tags
            items[i].rating = latest.rating
            items[i].note = latest.note
            items[i].lastUsedAt = latest.lastUsedAt
            if latest != items[i] { changed.append(items[i]) }
        }
        let hasChanges = items != wallpapers
        if hasChanges {
            if !invalidated.isEmpty {
                brokenWallpaperIDs.subtract(invalidated)
                colorExtractionAttempted.subtract(invalidated)
                systemDesktop.removeStills(for: invalidated)
                windowManager.resetFailureReports()
                thumbnails.remove(invalidated)
                for id in invalidated { smartFocusCache.removeValue(forKey: id) }
            }
            wallpapers = items
            pruneDanglingReferences()
            if isRunning {
                if !replacingConfiguration {
                    SpotlightIndexer.remove(ids: invalidated.filter { wallpaperIndex[$0] == nil })
                    SpotlightIndexer.index(changed)
                }
                updateAppRuleOverride()
                refreshDesktop()
            }
        }
        if isRunning && replacingConfiguration {
            SpotlightIndexer.removeAll()
            SpotlightIndexer.index(wallpapers)
        }
        if !result.syncedFolders.isEmpty {
            var updated = folderSubscriptions
            let now = Date()
            for index in updated.indices where result.syncedFolders.contains(updated[index].id) {
                updated[index].lastSyncedAt = now
            }
            folderSubscriptions = updated
        }
        if hasChanges || !result.syncedFolders.isEmpty { saveState() }
        if isRunning && (initial || hasChanges) {
            backfillDominantColors()
            maintainThumbnailCache(silent: true, forceBypassCooldown: initial)
        }
    }

    private func reportImport(_ result: WallpaperLibrary.ImportResult) {
        let importedPaths = Set(result.copied.map { $0.path })
        let added = wallpapers.filter { importedPaths.contains($0.url.path) }.count
        let failed = result.failed + max(0, result.copied.count - added)
        var details: [String] = []
        if result.renamed > 0 { details.append(L10n.t("%@ 张同名已改名", String(result.renamed))) }
        if result.duplicates > 0 { details.append(L10n.t("%@ 张已存在被跳过", String(result.duplicates))) }
        if failed > 0 { details.append(L10n.t("%@ 个文件未能导入", String(failed))) }
        if added > 0 {
            let summary = L10n.t("已导入 %@ 张壁纸", String(added))
            scheduleToast(([summary] + details).joined(separator: " · "), kind: failed > 0 ? .warning : .success)
        } else if !details.isEmpty {
            scheduleToast(details.joined(separator: " · "), kind: failed > 0 ? .warning : .info)
        } else {
            scheduleToast(L10n.t("没有找到可导入的图片或视频"), kind: .info)
        }
    }

    func restoreExcludedSources() {
        libraryGeneration += 1
        excludedSources.removeAll()
        saveState()
        rescanLibrary()
    }
}
