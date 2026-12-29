import Foundation

/// 缩略图磁盘缓存自动回收策略（纯逻辑，可单元自检）。
///
/// 回收规则（严格按序执行）：
/// 1. 只处理命名严格为 `<UUID>.jpg` 的文件，其他文件（`.DS_Store`、用户文件等）绝不触碰也不计入配额；
/// 2. 壁纸库中已不存在对应 ID 的缓存视为「孤立缓存」，优先全部清除（可在自动模式下开关）；
/// 3. 剩余有效缓存若超过容量上限 `limitBytes`，按最近访问/写入时间（LRU）从最旧开始淘汰，
///    一直删到剩余字节数不超过「低水位线」（默认上限的 85%），避免每次新增一张壁纸就触发一次淘汰抖动；
/// 4. 仍在保护名单（如当前桌面正在使用、刚请求生成中）的 ID 不淘汰，但若保护项本身已超上限也不会强行报错。
struct CacheMaintenancePolicy: Equatable, Sendable {
    /// 允许配置的容量上限（MB）范围
    static let allowedLimitMBRange: ClosedRange<Int> = 128...4096
    static let defaultLimitMB: Int = 512
    static let limitMBOptions: [Int] = [128, 256, 512, 1024, 2048]

    static func clampedLimitMB(_ value: Int) -> Int {
        min(max(allowedLimitMBRange.lowerBound, value), allowedLimitMBRange.upperBound)
    }

    struct Entry: Equatable, Sendable {
        let fileName: String
        let byteSize: Int64
        /// 最近访问时间（取文件修改时间；缓存命中时由缩略图加载器节流刷新）
        let lastUsedAt: Date

        init(fileName: String, byteSize: Int64, lastUsedAt: Date) {
            self.fileName = fileName
            self.byteSize = max(0, byteSize)
            self.lastUsedAt = lastUsedAt
        }

        /// 从 `<UUID>.jpg` 文件名解析壁纸 ID；非标准命名返回 nil。
        var wallpaperID: UUID? {
            CacheMaintenancePolicy.parseWallpaperID(from: fileName)
        }
    }

    struct Plan: Equatable, Sendable {
        /// 孤立缓存文件名（对应壁纸已不在壁纸库）
        var orphanNames: [String] = []
        /// 因超容量按 LRU 淘汰的缓存文件名
        var evictedNames: [String] = []
        var orphanBytes: Int64 = 0
        var evictedBytes: Int64 = 0
        /// 清理后剩余的有效缩略图占用字节
        var remainingBytes: Int64 = 0
        /// 清理前符合命名规范的缓存总字节
        var totalBytesBefore: Int64 = 0

        var removedNames: [String] { orphanNames + evictedNames }

        /// 根据实际删除成功的文件名回算精确的清理结果（失败的文件不会从统计中扣除）。
        func filteringSucceeded(_ succeededNames: Set<String>, entries: [Entry]) -> Plan {
            var copy = self
            copy.orphanNames = orphanNames.filter { succeededNames.contains($0) }
            copy.evictedNames = evictedNames.filter { succeededNames.contains($0) }
            let sizeByName = Dictionary(entries.map { ($0.fileName, $0.byteSize) }, uniquingKeysWith: { a, _ in a })
            copy.orphanBytes = copy.orphanNames.reduce(Int64(0)) { $0 + (sizeByName[$1] ?? 0) }
            copy.evictedBytes = copy.evictedNames.reduce(Int64(0)) { $0 + (sizeByName[$1] ?? 0) }
            let remainingNames = Set(entries.map { $0.fileName }).subtracting(copy.removedNames)
            copy.remainingBytes = entries.filter { remainingNames.contains($0.fileName) }.reduce(Int64(0)) { $0 + $1.byteSize }
            return copy
        }

        var reclaimedBytes: Int64 { orphanBytes + evictedBytes }
        var hasWork: Bool { !removedNames.isEmpty }
    }

    static func parseWallpaperID(from fileName: String) -> UUID? {
        guard fileName.lowercased().hasSuffix(".jpg") else { return nil }
        let base = String(fileName.dropLast(4))
        guard base.count == 36 else { return nil }
        return UUID(uuidString: base)
    }

    static func makePlan(
        entries: [Entry],
        validIDs: Set<UUID>,
        protectedIDs: Set<UUID> = [],
        limitMB: Int,
        removeOrphans: Bool = true,
        enforceLimit: Bool = true,
        lowWaterRatio: Double = 0.85
    ) -> Plan {
        var plan = Plan()
        let limitBytes = Int64(clampedLimitMB(limitMB)) * 1024 * 1024

        // 只管理标准命名的缩略图文件，同名忽略大小写去重保护
        var managed: [Entry] = []
        var seenNames = Set<String>()
        for e in entries.sorted(by: { $0.fileName < $1.fileName }) {
            guard e.wallpaperID != nil else { continue }
            let key = e.fileName.lowercased()
            guard !seenNames.contains(key) else { continue }
            seenNames.insert(key)
            managed.append(e)
        }

        var active: [Entry] = []
        for entry in managed {
            plan.totalBytesBefore += entry.byteSize
            let wid = entry.wallpaperID!
            let isValid = validIDs.contains(wid)
            if !isValid && removeOrphans {
                plan.orphanNames.append(entry.fileName)
                plan.orphanBytes += entry.byteSize
            } else {
                active.append(entry)
            }
        }

        var currentBytes = active.reduce(Int64(0)) { $0 + $1.byteSize }
        if enforceLimit && currentBytes > limitBytes {
            let ratio = min(max(0.1, lowWaterRatio), 1.0)
            let targetBytes = Int64(Double(limitBytes) * ratio)
            // 最久未使用优先；时间相同时按文件名排序保证结果可预测
            let sortedLRU = active.sorted { lhs, rhs in
                if lhs.lastUsedAt != rhs.lastUsedAt {
                    return lhs.lastUsedAt < rhs.lastUsedAt
                }
                return lhs.fileName < rhs.fileName
            }
            var remainingSet = Set(active.map { $0.fileName.lowercased() })
            for candidate in sortedLRU {
                guard currentBytes > targetBytes else { break }
                // 受保护项（当前桌面正在显示）仅在非保护项清完后才考虑
                if protectedIDs.contains(candidate.wallpaperID!) {
                    continue
                }
                plan.evictedNames.append(candidate.fileName)
                plan.evictedBytes += candidate.byteSize
                currentBytes -= candidate.byteSize
                remainingSet.remove(candidate.fileName.lowercased())
            }
            // 若全是受保护项且仍超上限，再对受保护项按 LRU 兜底，保证硬上限有效
            if currentBytes > targetBytes {
                for candidate in sortedLRU where remainingSet.contains(candidate.fileName.lowercased()) {
                    guard currentBytes > targetBytes else { break }
                    plan.evictedNames.append(candidate.fileName)
                    plan.evictedBytes += candidate.byteSize
                    currentBytes -= candidate.byteSize
                    remainingSet.remove(candidate.fileName.lowercased())
                }
            }
        }

        plan.remainingBytes = currentBytes
        return plan
    }
}
