import Foundation

/// 缩略图磁盘缓存管理器：记录最近访问时间（内存字典，零主线程 I/O），
/// 协调 `CacheMaintenancePolicy` 在后台执行孤立缓存清理与 LRU 容量回收。
@MainActor
final class ThumbnailCacheManager: ObservableObject {
    let cacheURL: URL

    @Published private(set) var isMaintaining = false
    @Published private(set) var lastReclaimedBytes: Int64 = 0
    @Published private(set) var lastCleanedDate: Date?

    /// 当前会话内的最近访问时间（非 @Published：在 View.body 读取缩略图时也会更新，不能触发视图重绘）
    private var sessionAccessDates: [UUID: Date] = [:]

    init(cacheURL: URL) {
        self.cacheURL = cacheURL
    }

    /// 记录缩略图被界面读取（在主线程执行纯内存写入）。
    func noteAccess(_ id: UUID) {
        sessionAccessDates[id] = Date()
    }

    func forgetAccess(_ id: UUID) {
        sessionAccessDates.removeValue(forKey: id)
    }

    /// 执行缓存整理。后台扫描文件元数据并按策略删除，完成后回到主线程汇报结果。
    func runMaintenance(
        validIDs: Set<UUID>,
        protectedIDs: Set<UUID>,
        limitMB: Int,
        removeOrphans: Bool,
        enforceLimit: Bool,
        onOrphansRemoved: ((Set<UUID>) -> Void)? = nil,
        completion: (@MainActor (CacheMaintenancePolicy.Plan) -> Void)? = nil
    ) {
        guard !isMaintaining else { return }
        isMaintaining = true

        let cacheURL = self.cacheURL
        let sessionDates = self.sessionAccessDates
        let fileManager = FileManager.default

        Task.detached(priority: .utility) { [weak self] in
            let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
            let urls = (try? fileManager.contentsOfDirectory(
                at: cacheURL,
                includingPropertiesForKeys: Array(keys),
                options: [.skipsHiddenFiles]
            )) ?? []

            var entries: [CacheMaintenancePolicy.Entry] = []
            for url in urls {
                let name = url.lastPathComponent
                guard let id = CacheMaintenancePolicy.parseWallpaperID(from: name) else { continue }
                guard let values = try? url.resourceValues(forKeys: keys),
                      values.isRegularFile == true else { continue }
                let size = Int64(values.fileSize ?? 0)
                let modDate = values.contentModificationDate ?? Date.distantPast
                let lastUsed = max(modDate, sessionDates[id] ?? .distantPast)
                entries.append(CacheMaintenancePolicy.Entry(fileName: name, byteSize: size, lastUsedAt: lastUsed))
            }

            let plan = CacheMaintenancePolicy.makePlan(
                entries: entries,
                validIDs: validIDs,
                protectedIDs: protectedIDs,
                limitMB: limitMB,
                removeOrphans: removeOrphans,
                enforceLimit: enforceLimit
            )

            var succeededNames = Set<String>()
            for name in plan.removedNames {
                let fileURL = cacheURL.appendingPathComponent(name)
                do {
                    try fileManager.removeItem(at: fileURL)
                    succeededNames.insert(name)
                } catch {
                    Log.image.warning("清理缩略图缓存失败 file=\(name, privacy: .public) error=\(error.localizedDescription, privacy: .public)")
                }
            }

            let finalPlan = plan.filteringSucceeded(succeededNames, entries: entries)
            let finalOrphanIDs = Set(finalPlan.orphanNames.compactMap { CacheMaintenancePolicy.parseWallpaperID(from: $0) })
            let finalReclaimed = finalPlan.reclaimedBytes

            await MainActor.run { [weak self] in
                guard let self else { return }
                self.isMaintaining = false
                self.lastReclaimedBytes = finalReclaimed
                self.lastCleanedDate = Date()
                for id in finalOrphanIDs {
                    self.sessionAccessDates.removeValue(forKey: id)
                }
                onOrphansRemoved?(finalOrphanIDs)
                Log.image.info("缩略图缓存整理完成：删除 \(finalPlan.removedNames.count) 个文件（孤立 \(finalPlan.orphanNames.count) 个），释放 \(finalReclaimed) 字节")
                completion?(finalPlan)
            }
        }
    }

    /// 估算磁盘上标准缩略图缓存的字节数（后台线程执行，供设置页即时显示使用）。
    nonisolated static func diskUsageBytes(cacheURL: URL) async -> Int64 {
        await Task.detached(priority: .utility) {
            let fileManager = FileManager.default
            let urls = (try? fileManager.contentsOfDirectory(
                at: cacheURL,
                includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            )) ?? []
            var total: Int64 = 0
            for url in urls where CacheMaintenancePolicy.parseWallpaperID(from: url.lastPathComponent) != nil {
                let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                guard values?.isRegularFile == true else { continue }
                total += Int64(values?.fileSize ?? 0)
            }
            return total
        }.value
    }
}
