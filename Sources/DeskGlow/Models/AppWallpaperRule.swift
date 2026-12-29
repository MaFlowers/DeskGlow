import Foundation

/// 按应用自动切换壁纸：当指定应用成为前台应用时，临时切换到对应壁纸。
struct AppWallpaperRule: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var bundleID: String
    var appName: String
    var wallpaperID: UUID
    var isEnabled: Bool
    /// 规则生效的显示器；nil 表示所有显示器
    var targetDisplayID: String?
    /// 仅当该应用处于全屏时生效
    var onlyWhenFullscreen: Bool
    /// 生效的小时范围（0...23，闭区间）；nil 表示全天
    var activeHourStart: Int?
    var activeHourEnd: Int?

    init(
        id: UUID = UUID(),
        bundleID: String,
        appName: String,
        wallpaperID: UUID,
        isEnabled: Bool = true,
        targetDisplayID: String? = nil,
        onlyWhenFullscreen: Bool = false,
        activeHourStart: Int? = nil,
        activeHourEnd: Int? = nil
    ) {
        self.id = id
        self.bundleID = bundleID
        self.appName = appName
        self.wallpaperID = wallpaperID
        self.isEnabled = isEnabled
        self.targetDisplayID = targetDisplayID
        self.onlyWhenFullscreen = onlyWhenFullscreen
        self.activeHourStart = activeHourStart
        self.activeHourEnd = activeHourEnd
    }

    private enum CodingKeys: String, CodingKey {
        case id, bundleID, appName, wallpaperID, isEnabled, targetDisplayID, onlyWhenFullscreen
        case activeHourStart, activeHourEnd
    }

    /// 兼容旧版 state.json：缺少新字段时回退默认值。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        bundleID = try c.decodeIfPresent(String.self, forKey: .bundleID) ?? ""
        appName = try c.decodeIfPresent(String.self, forKey: .appName) ?? bundleID
        wallpaperID = try c.decode(UUID.self, forKey: .wallpaperID)
        isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        targetDisplayID = try c.decodeIfPresent(String.self, forKey: .targetDisplayID)
        onlyWhenFullscreen = try c.decodeIfPresent(Bool.self, forKey: .onlyWhenFullscreen) ?? false
        activeHourStart = try c.decodeIfPresent(Int.self, forKey: .activeHourStart)
        activeHourEnd = try c.decodeIfPresent(Int.self, forKey: .activeHourEnd)
    }

    /// 给定小时是否在生效时段内（支持跨夜，如 22 → 6）。
    func isActive(atHour hour: Int) -> Bool {
        guard let start = activeHourStart, let end = activeHourEnd else { return true }
        if start == end { return hour == start }
        if start < end { return hour >= start && hour < end }
        return hour >= start || hour < end
    }

    var hourRangeText: String? {
        guard let start = activeHourStart, let end = activeHourEnd else { return nil }
        return String(format: "%02d:00–%02d:00", start, end)
    }
}

/// 纯逻辑：根据前台应用找出应当生效的规则。
enum AppWallpaperRules {
    /// 返回第一个启用的、bundleID 匹配（且满足全屏条件）的规则。
    static func matchingRule(
        for bundleID: String?,
        rules: [AppWallpaperRule],
        isFullscreen: Bool = false,
        hour: Int? = nil
    ) -> AppWallpaperRule? {
        matchingRules(for: bundleID, rules: rules, isFullscreen: isFullscreen, hour: hour).first
    }

    /// 解析某条规则应显示的壁纸；壁纸已被删除时返回 nil。
    static func wallpaper(for rule: AppWallpaperRule, in wallpapers: [Wallpaper]) -> Wallpaper? {
        wallpapers.first { $0.id == rule.wallpaperID }
    }

    /// 规则覆盖的显示器列表：targetDisplayID 为空时覆盖所有显示器。
    static func targetDisplayIDs(for rule: AppWallpaperRule, allDisplayIDs: [String]) -> [String] {
        guard let target = rule.targetDisplayID, allDisplayIDs.contains(target) else {
            return allDisplayIDs
        }
        return [target]
    }

    /// 某应用在前台时的全部生效规则（同一应用可以有多条，分别覆盖不同显示器）。
    static func matchingRules(
        for bundleID: String?,
        rules: [AppWallpaperRule],
        isFullscreen: Bool = false,
        hour: Int? = nil
    ) -> [AppWallpaperRule] {
        guard let bundleID, !bundleID.isEmpty else { return [] }
        return rules.filter { rule in
            guard rule.isEnabled && rule.bundleID == bundleID else { return false }
            if rule.onlyWhenFullscreen && !isFullscreen { return false }
            if let hour, !rule.isActive(atHour: hour) { return false }
            return true
        }
    }

    /// 把多条规则合并为「显示器 → 壁纸」的覆盖表。
    /// 同一显示器被多条规则命中时，后添加的规则优先（数组顺序靠后）。
    static func overlay(
        for rules: [AppWallpaperRule],
        wallpapers: [Wallpaper],
        allDisplayIDs: [String]
    ) -> [String: Wallpaper] {
        var result: [String: Wallpaper] = [:]
        for rule in rules {
            guard let item = wallpaper(for: rule, in: wallpapers) else { continue }
            for displayID in targetDisplayIDs(for: rule, allDisplayIDs: allDisplayIDs) {
                result[displayID] = item
            }
        }
        return result
    }
}
