import Foundation

/// 纯逻辑规则层：轮换队列、时间段映射、显示器分配、最近使用等，
/// 不依赖 AppKit / SwiftUI，便于单元测试与在多个入口间复用。
enum WallpaperRules {

    // MARK: - 轮换

    /// 给定当前壁纸，返回轮换队列中的下一张。
    static func nextWallpaper(
        in queue: [Wallpaper],
        after activeID: UUID?,
        order: RotationOrder,
        random: (([Wallpaper]) -> Wallpaper?) = { $0.randomElement() }
    ) -> Wallpaper? {
        guard !queue.isEmpty else { return nil }
        if order == .shuffle {
            let others = queue.filter { $0.id != activeID }
            return random(others.isEmpty ? queue : others)
        }
        if order == .ratingWeighted {
            // 高星优先：先按评分从高到低排序，同分保持原顺序，再在最高分一组里随机选（避免总是同一张）
            let others = queue.filter { $0.id != activeID }
            let pool = others.isEmpty ? queue : others
            let top = pool.map { $0.rating }.max() ?? 0
            let best = pool.filter { $0.rating == top }
            return random(best.isEmpty ? pool : best)
        }
        if let activeID, let index = queue.firstIndex(where: { $0.id == activeID }) {
            return queue[(index + 1) % queue.count]
        }
        return queue.first
    }

    /// 独立显示器模式：每块已分配壁纸的屏幕各自切到队列中的下一张。
    /// 返回新的分配字典；未分配的屏幕保持不变（继续保持系统桌面）。
    static func rotateCustomAssignments(
        _ assignments: [String: UUID],
        queue: [Wallpaper],
        order: RotationOrder,
        random: (([Wallpaper]) -> Wallpaper?) = { $0.randomElement() }
    ) -> (assignments: [String: UUID], changed: Bool) {
        var result = assignments
        var changed = false
        for (displayID, currentID) in assignments {
            guard let next = nextWallpaper(in: queue, after: currentID, order: order, random: random) else { continue }
            if next.id != currentID {
                result[displayID] = next.id
                changed = true
            }
        }
        return (result, changed)
    }

    // MARK: - 时间段

    /// 时间段切换：独立显示器模式下保留每屏分配（每块屏应用该时段壁纸），不退出独立模式。
    /// 返回 nil 表示当前模式无需修改分配。
    static func scheduleCustomAssignments(
        _ assignments: [String: UUID],
        slotWallpaperID: UUID?
    ) -> [String: UUID]? {
        guard let slotWallpaperID else { return nil }
        guard !assignments.isEmpty else { return nil }
        var result = assignments
        for key in result.keys {
            result[key] = slotWallpaperID
        }
        return result
    }

    // MARK: - 显示器分配

    /// 某块屏幕在「独立显示器」模式下应当显示的壁纸：只有明确分配过才返回，
    /// 未分配的屏幕返回 nil（保持系统桌面），不会回退到其他屏幕的壁纸。
    static func assignedWallpaper(
        for screenID: String,
        in assignments: [String: UUID],
        wallpapers: [Wallpaper],
        mode: DisplayMode
    ) -> Wallpaper? {
        if mode == .mirror, assignments.count == 1, let only = assignments.first {
            return wallpapers.first { $0.id == only.value }
        }
        guard let id = assignments[screenID] else { return nil }
        return wallpapers.first { $0.id == id }
    }

    /// 首次进入独立模式时，把当前全局壁纸复制给除目标屏幕外的其他屏幕。
    static func seedAssignmentsForCustom(
        displays: [String],
        currentWallpaperID: UUID?,
        targetDisplayID: String
    ) -> [String: UUID] {
        guard let currentWallpaperID else { return [:] }
        var result: [String: UUID] = [:]
        for id in displays where id != targetDisplayID {
            result[id] = currentWallpaperID
        }
        return result
    }

    // MARK: - 跟随主显示器

    /// 解析独立显示器模式下某块屏幕实际应显示的壁纸：
    /// - 该屏幕在 `followMainDisplays` 中：跟随主显示器当前分配的壁纸；
    /// - 否则取自己的分配；未分配返回 nil（保持系统桌面）。
    static func resolvedWallpaper(
        for screenID: String,
        in assignments: [String: UUID],
        followMainDisplays: Set<String>,
        mainDisplayID: String?,
        wallpapers: [Wallpaper]
    ) -> Wallpaper? {
        if followMainDisplays.contains(screenID), screenID != mainDisplayID {
            guard let mainID = mainDisplayID, let id = assignments[mainID] else { return nil }
            return wallpapers.first { $0.id == id }
        }
        guard let id = assignments[screenID] else { return nil }
        return wallpapers.first { $0.id == id }
    }

    // MARK: - 桌面计划

    /// 与平台无关的桌面渲染计划（由 AppState 转换为 WallpaperWindowManager.Plan）。
    struct DesktopPlanSpec: Equatable {
        var perScreen: [String: Wallpaper] = [:]
        var spanWallpaper: Wallpaper?
        var mode: DisplayMode = .mirror
    }

    /// 生成桌面渲染计划。
    /// - Parameters:
    ///   - includeAppRule: 是否应用「按应用自动切换」的临时覆盖。
    ///     窗口层（includeAppRule: true）会临时显示规则壁纸；系统桌面同步（includeAppRule: false）
    ///     始终保持用户自己的壁纸，避免打开应用时改写系统桌面壁纸。
    static func plan(
        displayIDs: [String],
        mode: DisplayMode,
        currentWallpaper: Wallpaper?,
        assignments: [String: UUID],
        wallpapers: [Wallpaper],
        followMainDisplays: Set<String> = [],
        mainDisplayID: String? = nil,
        appRuleWallpaper: Wallpaper? = nil,
        appRuleDisplayIDs: [String]? = nil,
        appRuleOverlay: [String: Wallpaper]? = nil,
        includeAppRule: Bool = true
    ) -> DesktopPlanSpec {
        var spec = DesktopPlanSpec()
        spec.mode = mode

        switch mode {
        case .mirror:
            if let current = currentWallpaper {
                for id in displayIDs {
                    spec.perScreen[id] = current
                }
            }
        case .extend:
            if let current = currentWallpaper, current.kind == .image, displayIDs.count > 1 {
                spec.spanWallpaper = current
            } else if let current = currentWallpaper {
                for id in displayIDs {
                    spec.perScreen[id] = current
                }
            }
        case .custom:
            for id in displayIDs {
                if let item = resolvedWallpaper(
                    for: id,
                    in: assignments,
                    followMainDisplays: followMainDisplays,
                    mainDisplayID: mainDisplayID,
                    wallpapers: wallpapers
                ) {
                    spec.perScreen[id] = item
                }
            }
        }

        // 命中应用规则：只作用于窗口层，可以只覆盖指定显示器
        if includeAppRule {
            if let overlay = appRuleOverlay, !overlay.isEmpty {
                // 叠加表已经为每块被覆盖的屏幕显式给出壁纸，不需要改动模式
                for id in displayIDs {
                    if let item = overlay[id] {
                        spec.perScreen[id] = item
                    }
                }
            } else if let ruleWallpaper = appRuleWallpaper {
                let targets = appRuleDisplayIDs ?? displayIDs
                for id in targets where displayIDs.contains(id) {
                    spec.perScreen[id] = ruleWallpaper
                }
                if targets.count == displayIDs.count {
                    spec.mode = .mirror
                }
            }
        }
        return spec
    }

    // MARK: - 标签与评分

    /// 按标签筛选壁纸（标签不区分大小写，空标签列表表示不筛选）。
    static func filterByTag(_ wallpapers: [Wallpaper], tag: String?) -> [Wallpaper] {
        guard let tag, !tag.isEmpty else { return wallpapers }
        let lower = tag.lowercased()
        return wallpapers.filter { item in
            item.tags.contains { $0.lowercased() == lower }
        }
    }

    /// 所有壁纸使用到的标签（去重、按名称排序）。
    static func allTags(in wallpapers: [Wallpaper]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for item in wallpapers {
            for tag in item.tags {
                let trimmed = tag.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                let key = trimmed.lowercased()
                if seen.insert(key).inserted {
                    result.append(trimmed)
                }
            }
        }
        return result.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// 规范化标签输入：去首尾空格、去重（不区分大小写）、过滤空串。
    static func normalizedTags(_ raw: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for tag in raw {
            let trimmed = tag.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if seen.insert(trimmed.lowercased()).inserted {
                result.append(trimmed)
            }
        }
        return result
    }

    /// 解析逗号 / 顿号 / 空格分隔的标签输入。
    static func parseTags(_ text: String) -> [String] {
        let separators = CharacterSet(charactersIn: ",，、;；")
        let parts = text.components(separatedBy: separators)
        return normalizedTags(parts)
    }

    // MARK: - 时间段与播放列表

    /// 某时段实际生效的壁纸队列：若为该时段指定了播放列表（且列表非空），优先使用它。
    static func scheduleQueue(
        for slot: TimeSlot,
        slotWallpaperID: UUID?,
        slotPlaylistID: UUID?,
        playlists: [Playlist],
        wallpapers: [Wallpaper]
    ) -> [Wallpaper] {
        if let playlistID = slotPlaylistID,
           let playlist = playlists.first(where: { $0.id == playlistID }) {
            let items = playlist.wallpaperIDs.compactMap { id in wallpapers.first { $0.id == id } }
            if !items.isEmpty { return items }
        }
        if let id = slotWallpaperID, let item = wallpapers.first(where: { $0.id == id }) {
            return [item]
        }
        return []
    }

    /// 周末（周六、周日）时优先使用周末播放列表；否则回退默认轮换队列。
    static func isWeekend(date: Date = Date(), calendar: Calendar = .current) -> Bool {
        let weekday = calendar.component(.weekday, from: date)
        return weekday == 1 || weekday == 7
    }

    /// 某时段内随机取一张（用于播放列表型时段切换）。
    static func pickFromScheduleQueue(_ queue: [Wallpaper], avoiding currentID: UUID?) -> Wallpaper? {
        guard !queue.isEmpty else { return nil }
        if queue.count == 1 { return queue.first }
        let others = queue.filter { $0.id != currentID }
        return others.randomElement() ?? queue.first
    }

    // MARK: - 未使用筛选

    /// 找出「未使用」的壁纸：不在收藏、不在任何播放列表、不是当前壁纸、不在每屏分配、不在时间段、不在按应用规则。
    static func unusedWallpapers(
        _ wallpapers: [Wallpaper],
        favorites: Set<UUID>,
        playlists: [Playlist],
        currentWallpaperID: UUID?,
        perScreenAssignments: [String: UUID],
        scheduleWallpapers: [TimeSlot: UUID],
        appRules: [AppWallpaperRule]
    ) -> [Wallpaper] {
        let used = referencedIDs(favorites: favorites, playlists: playlists, currentWallpaperID: currentWallpaperID,
                                 perScreenAssignments: perScreenAssignments, scheduleWallpapers: scheduleWallpapers, appRules: appRules)
        return wallpapers.filter { !used.contains($0.id) }
    }

    static func referencedIDs(favorites: Set<UUID>, playlists: [Playlist], currentWallpaperID: UUID?,
                              perScreenAssignments: [String: UUID], scheduleWallpapers: [TimeSlot: UUID],
                              appRules: [AppWallpaperRule]) -> Set<UUID> {
        var used = favorites
        if let currentWallpaperID { used.insert(currentWallpaperID) }
        used.formUnion(perScreenAssignments.values)
        used.formUnion(scheduleWallpapers.values)
        for playlist in playlists { used.formUnion(playlist.wallpaperIDs) }
        for rule in appRules { used.insert(rule.wallpaperID) }
        return used
    }

    // MARK: - 独立显示器轮换范围

    /// 独立模式下每块屏幕的轮换队列：优先该屏幕自己的播放列表，否则回退全局队列。
    static func rotationQueue(
        for displayID: String,
        perDisplayPlaylist: [String: UUID],
        playlists: [Playlist],
        wallpapers: [Wallpaper],
        fallback: [Wallpaper]
    ) -> [Wallpaper] {
        guard let playlistID = perDisplayPlaylist[displayID],
              let playlist = playlists.first(where: { $0.id == playlistID }) else {
            return fallback
        }
        let items = playlist.wallpaperIDs.compactMap { id in wallpapers.first { $0.id == id } }
        return items.isEmpty ? fallback : items
    }

    // MARK: - 定时任务

    /// 找出在给定时刻（分钟级）应当触发且尚未触发过的任务。
    /// 返回匹配的任务列表；调用方负责记录已触发。
    static func dueTasks(_ tasks: [ScheduledTask], at date: Date, calendar: Calendar = .current) -> [ScheduledTask] {
        let comps = calendar.dateComponents([.hour, .minute], from: date)
        let hour = comps.hour ?? 0
        let minute = comps.minute ?? 0
        return tasks.filter { $0.isEnabled && $0.hour == hour && $0.minute == minute }
    }

    /// 从任务指定的来源（播放列表优先，其次单张壁纸）解析出目标壁纸。
    static func taskTarget(
        _ task: ScheduledTask,
        wallpapers: [Wallpaper],
        playlists: [Playlist],
        avoiding currentID: UUID? = nil
    ) -> Wallpaper? {
        if let playlistID = task.playlistID,
           let playlist = playlists.first(where: { $0.id == playlistID }) {
            let items = playlist.wallpaperIDs.compactMap { id in wallpapers.first { $0.id == id } }
            if let picked = pickFromScheduleQueue(items, avoiding: currentID) {
                return picked
            }
        }
        if let id = task.wallpaperID {
            return wallpapers.first { $0.id == id }
        }
        return nil
    }

    // MARK: - 相似图片（重复检测）

    /// 按媒体类型和分辨率分桶，再按大小排序。每组最大与最小文件相差不超过 2%。
    /// 每张壁纸只属于一组，以原顺序靠前的 ID 为组首，不再构造所有两两组合。
    static func suspectedDuplicates(in wallpapers: [Wallpaper]) -> [UUID: [UUID]] {
        struct SizeKey: Hashable {
            let kind: WallpaperKind
            let width: Int
            let height: Int
        }
        var buckets: [SizeKey: [Int]] = [:]
        for (index, item) in wallpapers.enumerated() where item.fileSize > 0 && item.pixelWidth > 0 && item.pixelHeight > 0 {
            buckets[SizeKey(kind: item.kind, width: item.pixelWidth, height: item.pixelHeight), default: []].append(index)
        }

        var result: [UUID: [UUID]] = [:]
        for values in buckets.values where values.count > 1 {
            let sorted = values.sorted { wallpapers[$0].fileSize < wallpapers[$1].fileSize }
            var start = 0
            while start + 1 < sorted.count {
                let smallest = wallpapers[sorted[start]].fileSize
                var end = start + 1
                while end < sorted.count {
                    let largest = wallpapers[sorted[end]].fileSize
                    // 使用整数运算保证阈值精确，避免乘法溢出。
                    if largest - smallest > largest / 50 { break }
                    end += 1
                }
                if end > start + 1 {
                    let members = sorted[start..<end].sorted()
                    result[wallpapers[members[0]].id] = members.dropFirst().map { wallpapers[$0].id }
                }
                start = end
            }
        }
        return result
    }

    // MARK: - 使用统计

    /// 把当前壁纸的使用时长累计进统计表（以「开始使用时间 → 现在」的间隔累加）。
    static func accumulatingUsage(
        _ stats: [UUID: WallpaperUsage],
        wallpaperID: UUID?,
        since start: Date?,
        now: Date = Date()
    ) -> [UUID: WallpaperUsage] {
        guard let wallpaperID, let start else { return stats }
        let delta = max(0, now.timeIntervalSince(start))
        guard delta > 0 else { return stats }
        var result = stats
        var entry = result[wallpaperID] ?? WallpaperUsage()
        entry.totalSeconds += delta
        result[wallpaperID] = entry
        return result
    }

    /// 记录一次应用（次数 +1）。
    static func countingUsage(_ stats: [UUID: WallpaperUsage], wallpaperID: UUID) -> [UUID: WallpaperUsage] {
        var result = stats
        var entry = result[wallpaperID] ?? WallpaperUsage()
        if entry.count < Int.max { entry.count += 1 }
        result[wallpaperID] = entry
        return result
    }

    // MARK: - 外观壁纸

    /// 按系统外观选择壁纸：深色用 darkID，浅色用 lightID，缺省时回退到另一个或当前壁纸。
    static func appearanceWallpaper(
        _ appearance: AppearanceWallpaper,
        isDark: Bool,
        wallpapers: [Wallpaper],
        fallback: Wallpaper?
    ) -> Wallpaper? {
        let preferredID = isDark ? appearance.darkID : appearance.lightID
        let otherID = isDark ? appearance.lightID : appearance.darkID
        if let id = preferredID, let item = wallpapers.first(where: { $0.id == id }) {
            return item
        }
        if let id = otherID, let item = wallpapers.first(where: { $0.id == id }) {
            return item
        }
        return fallback
    }

    // MARK: - 拼贴

    /// 把若干壁纸（最多 4 张）按 2×2 网格顺序排列，不足 4 张时循环补齐。
    static func collageItems(_ ids: [UUID], wallpapers: [Wallpaper]) -> [Wallpaper] {
        let items = ids.compactMap { id in wallpapers.first { $0.id == id } }
        guard !items.isEmpty else { return [] }
        var result: [Wallpaper] = []
        for index in 0..<4 {
            result.append(items[index % items.count])
        }
        return result
    }

    // MARK: - 最近使用

    static let recentLimit = 12

    static func recordingRecent(_ recent: [UUID], id: UUID) -> [UUID] {
        var result = recent.filter { $0 != id }
        result.insert(id, at: 0)
        if result.count > recentLimit {
            result = Array(result.prefix(recentLimit))
        }
        return result
    }

    /// 调整播放列表内壁纸顺序：把 `id` 移动到目标索引（自动裁剪越界索引，原列表越短则附加到末尾）。
    static func movingPlaylistWallpaper(_ ids: [UUID], id: UUID, to targetIndex: Int) -> [UUID] {
        guard let from = ids.firstIndex(of: id) else { return ids }
        var result = ids
        result.remove(at: from)
        let clamped = min(max(0, targetIndex), result.count)
        result.insert(id, at: clamped)
        return result
    }

    /// 菜单栏「快速切换」：最近使用的壁纸在前，不足时用壁纸库其余壁纸补齐，最多 8 张。
    static func quickSwitch(_ recent: [UUID], wallpapers: [Wallpaper], limit: Int = 8, index: [UUID: Wallpaper]? = nil) -> [Wallpaper] {
        guard limit > 0 else { return [] }
        let byID = index ?? Dictionary(wallpapers.lazy.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var result: [Wallpaper] = []
        var seen = Set<UUID>()
        for id in recent {
            guard let item = byID[id], !seen.contains(id) else { continue }
            result.append(item)
            seen.insert(id)
            if result.count == limit { return result }
        }
        for item in wallpapers where !seen.contains(item.id) {
            result.append(item)
            seen.insert(item.id)
            if result.count == limit { break }
        }
        return result
    }
}
