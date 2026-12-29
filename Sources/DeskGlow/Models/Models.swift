import Foundation
import CoreGraphics

// MARK: - 应用信息

enum AppInfo {
    /// 从 .app 包的 Info.plist 读取版本号；直接 `swift run` 运行时回退为 "1.1.0"。
    static var version: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.1.0"
    }
}

extension WallpaperKind {
    var label: String {
        switch self {
        case .image: return L10n.t("静态壁纸")
        case .video: return L10n.t("动态壁纸")
        }
    }
}

// MARK: - 壁纸模型

struct Wallpaper: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    var name: String
    var url: URL
    var kind: WallpaperKind
    var source: WallpaperSource
    var pixelWidth: Int
    var pixelHeight: Int
    var fileSize: Int64
    var duration: Double?
    var folderName: String?
    var folderPath: String?
    var dateAdded: Date
    /// 用于识别保留名称、大小不变的原地替换。旧版记录在第一次扫描时补齐。
    var fileModifiedAt: Date?
    /// 用户标签（如「夜景」「动漫」「工作」），可空
    var tags: [String] = []
    /// 用户评分 0–5（0 表示未评分）
    var rating: Int = 0
    /// 备注（一句话描述）
    var note: String = ""
    /// 最近一次被应用为壁纸的时间
    var lastUsedAt: Date?
    /// 主色调 HEX（如 "#3A7BD5"），未提取或提取失败时为 nil
    var dominantColorHex: String?
    /// 主色调色系原始值（ColorFamily.rawValue），冗余存储便于快速匹配与人工核对
    var colorFamilyRaw: String?

    /// 解析出的主色色系：优先使用已校验的枚举值，兼容只有 HEX 的旧数据。
    var dominantColorFamily: ColorFamily? {
        ColorFamily.resolve(hex: dominantColorHex, rawFamily: colorFamilyRaw)
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, url, kind, source, pixelWidth, pixelHeight, fileSize
        case duration, folderName, folderPath, dateAdded, fileModifiedAt, tags, rating, note, lastUsedAt
        case dominantColorHex, colorFamilyRaw
    }

    /// 兼容旧版 state.json：新增的 tags / rating 缺失时回退默认值。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        url = try c.decode(URL.self, forKey: .url)
        kind = try c.decodeIfPresent(WallpaperKind.self, forKey: .kind) ?? .image
        source = try c.decodeIfPresent(WallpaperSource.self, forKey: .source) ?? .library(relativePath: url.lastPathComponent)
        pixelWidth = min(Int(Int32.max), max(0, try c.decodeIfPresent(Int.self, forKey: .pixelWidth) ?? 0))
        pixelHeight = min(Int(Int32.max), max(0, try c.decodeIfPresent(Int.self, forKey: .pixelHeight) ?? 0))
        fileSize = max(0, try c.decodeIfPresent(Int64.self, forKey: .fileSize) ?? 0)
        duration = try c.decodeIfPresent(Double.self, forKey: .duration).flatMap { $0 > 0 && $0 <= Double(Int32.max) ? $0 : nil }
        folderName = try c.decodeIfPresent(String.self, forKey: .folderName)
        folderPath = try c.decodeIfPresent(String.self, forKey: .folderPath)
        dateAdded = try c.decodeIfPresent(Date.self, forKey: .dateAdded) ?? Date()
        fileModifiedAt = try c.decodeIfPresent(Date.self, forKey: .fileModifiedAt)
        tags = WallpaperRules.normalizedTags(try c.decodeIfPresent([String].self, forKey: .tags) ?? [])
        rating = min(5, max(0, try c.decodeIfPresent(Int.self, forKey: .rating) ?? 0))
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        lastUsedAt = try c.decodeIfPresent(Date.self, forKey: .lastUsedAt)
        dominantColorHex = try c.decodeIfPresent(String.self, forKey: .dominantColorHex)
        let rawFamily = try c.decodeIfPresent(String.self, forKey: .colorFamilyRaw)
        colorFamilyRaw = ColorFamily.resolve(hex: dominantColorHex, rawFamily: rawFamily)?.rawValue
    }

    init(
        id: UUID,
        name: String,
        url: URL,
        kind: WallpaperKind,
        source: WallpaperSource,
        pixelWidth: Int,
        pixelHeight: Int,
        fileSize: Int64,
        duration: Double?,
        folderName: String?,
        folderPath: String?,
        dateAdded: Date,
        tags: [String] = [],
        rating: Int = 0,
        note: String = "",
        lastUsedAt: Date? = nil,
        dominantColorHex: String? = nil,
        colorFamilyRaw: String? = nil
    ) {
        self.id = id
        self.name = name
        self.url = url
        self.kind = kind
        self.source = source
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.fileSize = fileSize
        self.duration = duration
        self.folderName = folderName
        self.folderPath = folderPath
        self.dateAdded = dateAdded
        self.tags = tags
        self.rating = rating
        self.note = note
        self.lastUsedAt = lastUsedAt
        self.dominantColorHex = dominantColorHex
        self.colorFamilyRaw = ColorFamily.resolve(hex: dominantColorHex, rawFamily: colorFamilyRaw)?.rawValue
    }

    struct MediaVersion: Hashable, Sendable {
        let id: UUID
        let url: URL
        let size: Int64
        let modifiedAt: Date?
    }

    var mediaVersion: MediaVersion {
        MediaVersion(id: id, url: url, size: fileSize, modifiedAt: fileModifiedAt)
    }

    var renderKey: String {
        "\(id)|\(url.path)|\(fileSize)|\(fileModifiedAt?.timeIntervalSinceReferenceDate ?? 0)"
    }

    var resolutionText: String {
        guard pixelWidth > 0, pixelHeight > 0 else { return "—" }
        return "\(pixelWidth) × \(pixelHeight)"
    }

    var aspectRatio: Double {
        guard pixelHeight > 0 else { return 16.0 / 9.0 }
        return Double(pixelWidth) / Double(pixelHeight)
    }

    var isPortrait: Bool { aspectRatio < 0.9 }

    var isUltraWide: Bool { aspectRatio >= 2.2 }

    var is4KOrHigher: Bool { max(pixelWidth, pixelHeight) >= 3840 }

    var sizeText: String {
        ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
    }

    var durationText: String? {
        guard let duration, duration > 0 else { return nil }
        let total = Int(duration.rounded())
        let minutes = total / 60
        let seconds = total % 60
        return String(format: "%d:%02d", minutes, seconds)
    }

    var shortName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? L10n.t("未命名壁纸") : trimmed
    }

    var kindSymbol: String {
        switch kind {
        case .image: return "photo"
        case .video: return "play.rectangle.fill"
        }
    }

    var kindText: String {
        switch kind {
        case .image: return L10n.t("静态")
        case .video: return L10n.t("动态")
        }
    }
}

// MARK: - 动态壁纸播放控制

enum VideoPlaybackRate: Double, CaseIterable, Identifiable, Sendable {
    case half = 0.5
    case normal = 1.0
    case double = 2.0

    var id: Double { rawValue }

    var label: String {
        switch self {
        case .half: return L10n.t("0.5× 慢放")
        case .normal: return L10n.t("1× 正常")
        case .double: return L10n.t("2× 快放")
        }
    }

    static func closest(_ value: Double) -> VideoPlaybackRate {
        allCases.min { abs($0.rawValue - value) < abs($1.rawValue - value) } ?? .normal
    }
}

/// 静态壁纸暂停时用于系统桌面的封面帧时间点
enum VideoStillFrame: Double, CaseIterable, Identifiable, Sendable {
    case first = 0
    case oneSecond = 1
    case threeSeconds = 3
    case fiveSeconds = 5

    var id: Double { rawValue }

    var label: String {
        switch self {
        case .first: return L10n.t("第 1 帧")
        case .oneSecond: return L10n.t("第 1 秒")
        case .threeSeconds: return L10n.t("第 3 秒")
        case .fiveSeconds: return L10n.t("第 5 秒")
        }
    }

    static func closest(_ value: Double) -> VideoStillFrame {
        allCases.min { abs($0.rawValue - value) < abs($1.rawValue - value) } ?? .oneSecond
    }
}

// MARK: - 互动效果强度

enum ParallaxStrength: String, Codable, CaseIterable, Identifiable, Sendable {
    case light
    case standard
    case strong

    var id: String { rawValue }

    var label: String {
        switch self {
        case .light: return L10n.t("轻微")
        case .standard: return L10n.t("标准")
        case .strong: return L10n.t("明显")
        }
    }

    /// 相对标准档的平移倍率（标准档最大偏移 16pt）
    var multiplier: CGFloat {
        switch self {
        case .light: return 0.5
        case .standard: return 1.0
        case .strong: return 1.6
        }
    }
}

enum GlowStrength: String, Codable, CaseIterable, Identifiable, Sendable {
    case subtle
    case standard
    case bright

    var id: String { rawValue }

    var label: String {
        switch self {
        case .subtle: return L10n.t("柔和")
        case .standard: return L10n.t("标准")
        case .bright: return L10n.t("明亮")
        }
    }

    /// 光晕中心不透明度
    var opacity: Double {
        switch self {
        case .subtle: return 0.12
        case .standard: return 0.20
        case .bright: return 0.32
        }
    }
}

// MARK: - 场景（一整套壁纸配置）

/// 场景：保存一套「当前壁纸 + 显示器模式 + 每屏分配 + 跟随主屏」，可一键切换。
struct WallpaperScene: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var name: String
    var currentWallpaperID: UUID?
    var displayMode: DisplayMode
    var perScreenAssignments: [String: UUID]
    var followMainDisplays: Set<String>
    // 轮换设置（作为「整套配置」的一部分随场景切换）
    var rotationEnabled: Bool = false
    var rotationInterval: RotationInterval = .thirtyMinutes
    var rotationOrder: RotationOrder = .sequential
    var rotationPlaylistID: UUID?
    // 时间段切换设置
    var scheduleEnabled: Bool = false
    var scheduleWallpapers: [TimeSlot: UUID] = [:]
    var schedulePlaylists: [TimeSlot: UUID] = [:]
    var scheduleStartHours: [TimeSlot: Int] = TimeSlot.defaultStartHours
    // 拼贴与填充
    var collageEnabled: Bool = false
    var collageWallpaperIDs: [UUID] = []
    var fillMode: WallpaperFillMode = .fill
    var fillFocus: FillFocus = .center
    var adjustment: WallpaperAdjustment = .neutral

    init(
        id: UUID = UUID(),
        name: String,
        currentWallpaperID: UUID?,
        displayMode: DisplayMode,
        perScreenAssignments: [String: UUID],
        followMainDisplays: Set<String>,
        rotationEnabled: Bool = false,
        rotationInterval: RotationInterval = .thirtyMinutes,
        rotationOrder: RotationOrder = .sequential,
        rotationPlaylistID: UUID? = nil,
        scheduleEnabled: Bool = false,
        scheduleWallpapers: [TimeSlot: UUID] = [:],
        schedulePlaylists: [TimeSlot: UUID] = [:],
        scheduleStartHours: [TimeSlot: Int] = TimeSlot.defaultStartHours,
        collageEnabled: Bool = false,
        collageWallpaperIDs: [UUID] = [],
        fillMode: WallpaperFillMode = .fill,
        fillFocus: FillFocus = .center,
        adjustment: WallpaperAdjustment = .neutral
    ) {
        self.id = id
        self.name = name
        self.currentWallpaperID = currentWallpaperID
        self.displayMode = displayMode
        self.perScreenAssignments = perScreenAssignments
        self.followMainDisplays = followMainDisplays
        self.rotationEnabled = rotationEnabled
        self.rotationInterval = rotationInterval
        self.rotationOrder = rotationOrder
        self.rotationPlaylistID = rotationPlaylistID
        self.scheduleEnabled = scheduleEnabled
        self.scheduleWallpapers = scheduleWallpapers
        self.schedulePlaylists = schedulePlaylists
        self.scheduleStartHours = scheduleStartHours
        self.collageEnabled = collageEnabled
        self.collageWallpaperIDs = collageWallpaperIDs
        self.fillMode = fillMode
        self.fillFocus = fillFocus
        self.adjustment = adjustment.normalized
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, currentWallpaperID, displayMode, perScreenAssignments, followMainDisplays
        case rotationEnabled, rotationInterval, rotationOrder, rotationPlaylistID
        case scheduleEnabled, scheduleWallpapers, schedulePlaylists, scheduleStartHours
        case collageEnabled, collageWallpaperIDs, fillMode, fillFocus, adjustment
    }

    /// 兼容旧版 state.json：缺少轮换字段时回退默认值。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? L10n.t("场景")
        currentWallpaperID = try c.decodeIfPresent(UUID.self, forKey: .currentWallpaperID)
        displayMode = try c.decodeIfPresent(DisplayMode.self, forKey: .displayMode) ?? .mirror
        perScreenAssignments = try c.decodeIfPresent([String: UUID].self, forKey: .perScreenAssignments) ?? [:]
        followMainDisplays = try c.decodeIfPresent(Set<String>.self, forKey: .followMainDisplays) ?? []
        rotationEnabled = try c.decodeIfPresent(Bool.self, forKey: .rotationEnabled) ?? false
        rotationInterval = try c.decodeIfPresent(RotationInterval.self, forKey: .rotationInterval) ?? .thirtyMinutes
        rotationOrder = try c.decodeIfPresent(RotationOrder.self, forKey: .rotationOrder) ?? .sequential
        rotationPlaylistID = try c.decodeIfPresent(UUID.self, forKey: .rotationPlaylistID)
        scheduleEnabled = try c.decodeIfPresent(Bool.self, forKey: .scheduleEnabled) ?? false
        scheduleWallpapers = try c.decodeIfPresent([TimeSlot: UUID].self, forKey: .scheduleWallpapers) ?? [:]
        schedulePlaylists = try c.decodeIfPresent([TimeSlot: UUID].self, forKey: .schedulePlaylists) ?? [:]
        scheduleStartHours = TimeSlot.normalizedStartHours(try c.decodeIfPresent([TimeSlot: Int].self, forKey: .scheduleStartHours) ?? [:])
        collageEnabled = try c.decodeIfPresent(Bool.self, forKey: .collageEnabled) ?? false
        collageWallpaperIDs = try c.decodeIfPresent([UUID].self, forKey: .collageWallpaperIDs) ?? []
        fillMode = try c.decodeIfPresent(WallpaperFillMode.self, forKey: .fillMode) ?? .fill
        fillFocus = try c.decodeIfPresent(FillFocus.self, forKey: .fillFocus) ?? .center
        adjustment = (try c.decodeIfPresent(WallpaperAdjustment.self, forKey: .adjustment) ?? .neutral).normalized
    }
}

// MARK: - 定时任务（任意时刻 + 壁纸/播放列表）

/// 每天固定时刻执行的任务：切换壁纸或播放列表。
struct ScheduledTask: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var hour: Int
    var minute: Int
    var wallpaperID: UUID?
    var playlistID: UUID?
    var isEnabled: Bool

    init(
        id: UUID = UUID(),
        hour: Int,
        minute: Int = 0,
        wallpaperID: UUID? = nil,
        playlistID: UUID? = nil,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.hour = min(23, max(0, hour))
        self.minute = min(59, max(0, minute))
        self.wallpaperID = wallpaperID
        self.playlistID = playlistID
        self.isEnabled = isEnabled
    }

    var timeText: String {
        String(format: "%02d:%02d", hour, minute)
    }

    /// 距下一个触发时刻的秒数（用于展示与调度判断）。
    func secondsUntilNext(after date: Date = Date(), calendar: Calendar = .current) -> TimeInterval {
        let now = calendar.dateComponents([.hour, .minute, .second], from: date)
        let nowSeconds = (now.hour ?? 0) * 3600 + (now.minute ?? 0) * 60 + (now.second ?? 0)
        let targetSeconds = hour * 3600 + minute * 60
        let diff = targetSeconds - nowSeconds
        return TimeInterval(diff > 0 ? diff : diff + 24 * 3600)
    }
}

// MARK: - 文件夹订阅

/// 订阅一个外部文件夹：文件变化时自动同步进壁纸库。
struct FolderSubscription: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var path: String
    var isEnabled: Bool
    var lastSyncedAt: Date?

    init(id: UUID = UUID(), path: String, isEnabled: Bool = true, lastSyncedAt: Date? = nil) {
        self.id = id
        self.path = path
        self.isEnabled = isEnabled
        self.lastSyncedAt = lastSyncedAt
    }

    var url: URL { URL(fileURLWithPath: path) }
    var name: String { url.lastPathComponent }
}

// MARK: - 壁纸使用统计

/// 每张壁纸的使用次数与总时长。
struct WallpaperUsage: Codable, Hashable, Sendable {
    var count: Int = 0
    var totalSeconds: Double = 0
}

// MARK: - 按系统外观切换

/// 系统浅色 / 深色外观下分别指定的壁纸。
struct AppearanceWallpaper: Codable, Hashable, Sendable {
    var lightID: UUID?
    var darkID: UUID?

    var isEmpty: Bool { lightID == nil && darkID == nil }
}

// MARK: - 多显示器展示模式

enum DisplayMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case mirror
    case extend
    case custom

    var id: String { rawValue }

    var label: String {
        switch self {
        case .mirror: return L10n.t("所有显示器相同")
        case .extend: return L10n.t("跨屏延展")
        case .custom: return L10n.t("每个显示器独立")
        }
    }

    var detail: String {
        switch self {
        case .mirror: return L10n.t("每块屏幕显示同一张壁纸")
        case .extend: return L10n.t("一张壁纸按显示器拼接铺满")
        case .custom: return L10n.t("为每块屏幕单独指定壁纸")
        }
    }
}

// MARK: - 轮换间隔

enum RotationInterval: Int, Codable, CaseIterable, Identifiable, Sendable {
    case tenSeconds = 10
    case thirtySeconds = 30
    case oneMinute = 60
    case twoMinutes = 120
    case fiveMinutes = 300
    case fifteenMinutes = 900
    case thirtyMinutes = 1800
    case hourly = 3600
    case twoHours = 7200
    case sixHours = 21600
    case twelveHours = 43200
    case daily = 86400

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .tenSeconds: return L10n.t("每 10 秒")
        case .thirtySeconds: return L10n.t("每 30 秒")
        case .oneMinute: return L10n.t("每 1 分钟")
        case .twoMinutes: return L10n.t("每 2 分钟")
        case .fiveMinutes: return L10n.t("每 5 分钟")
        case .fifteenMinutes: return L10n.t("每 15 分钟")
        case .thirtyMinutes: return L10n.t("每 30 分钟")
        case .hourly: return L10n.t("每小时")
        case .twoHours: return L10n.t("每 2 小时")
        case .sixHours: return L10n.t("每 6 小时")
        case .twelveHours: return L10n.t("每 12 小时")
        case .daily: return L10n.t("每天")
        }
    }
}

/// 壁纸库排序方式
enum LibrarySort: String, CaseIterable, Identifiable, Sendable {
    case nameAscending
    case nameDescending
    case newest
    case oldest
    case resolution
    case favoritesFirst
    case lastUsed
    case ratingDescending

    var id: String { rawValue }

    var label: String {
        switch self {
        case .nameAscending: return L10n.t("名称 A → Z")
        case .nameDescending: return L10n.t("名称 Z → A")
        case .newest: return L10n.t("最近添加")
        case .oldest: return L10n.t("最早添加")
        case .resolution: return L10n.t("分辨率从高到低")
        case .favoritesFirst: return L10n.t("收藏置顶")
        case .lastUsed: return L10n.t("最近使用")
        case .ratingDescending: return L10n.t("评分从高到低")
        }
    }

    var symbol: String {
        switch self {
        case .nameAscending: return "textformat.abc"
        case .nameDescending: return "textformat.abc"
        case .newest: return "clock.arrow.circlepath"
        case .oldest: return "clock"
        case .resolution: return "rectangle.dashed"
        case .favoritesFirst: return "heart"
        case .lastUsed: return "clock.arrow.circlepath"
        case .ratingDescending: return "star.fill"
        }
    }
}

/// 填充（裁切）模式下的焦点位置：决定画面偏向哪一侧。
enum FillFocus: String, Codable, CaseIterable, Identifiable, Sendable {
    case auto
    case center
    case top
    case bottom
    case left
    case right

    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto: return L10n.t("智能")
        case .center: return L10n.t("居中")
        case .top: return L10n.t("偏上")
        case .bottom: return L10n.t("偏下")
        case .left: return L10n.t("偏左")
        case .right: return L10n.t("偏右")
        }
    }

    /// 相对画布的偏移（-1...1），用于平移图片层。
    var offset: CGPoint {
        switch self {
        case .auto, .center: return .zero
        case .top: return CGPoint(x: 0, y: -1)
        case .bottom: return CGPoint(x: 0, y: 1)
        case .left: return CGPoint(x: -1, y: 0)
        case .right: return CGPoint(x: 1, y: 0)
        }
    }
}

// MARK: - 壁纸填充方式

/// 壁纸在屏幕上的填充方式（针对非 16:9 屏幕、超宽屏或竖屏）。
enum WallpaperFillMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case fill
    case fit
    case stretch

    var id: String { rawValue }

    var label: String {
        switch self {
        case .fill: return L10n.t("填充（裁切）")
        case .fit: return L10n.t("适应（留黑边）")
        case .stretch: return L10n.t("拉伸铺满")
        }
    }
}

/// 壁纸库快速筛选
enum LibraryAspectFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case landscape
    case portrait
    case ultrawide
    case highResolution
    case addedLastWeek
    case highRated

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: return L10n.t("全部比例")
        case .landscape: return L10n.t("横屏")
        case .portrait: return L10n.t("竖屏")
        case .ultrawide: return L10n.t("超宽屏")
        case .highResolution: return L10n.t("4K 及以上")
        case .addedLastWeek: return L10n.t("最近 7 天添加")
        case .highRated: return L10n.t("4 星及以上")
        }
    }

    func matches(_ wallpaper: Wallpaper) -> Bool {
        switch self {
        case .all: return true
        case .landscape: return wallpaper.aspectRatio >= 1.2 && !wallpaper.isUltraWide
        case .portrait: return wallpaper.isPortrait
        case .ultrawide: return wallpaper.isUltraWide
        case .highResolution: return wallpaper.is4KOrHigher
        case .addedLastWeek:
            return wallpaper.dateAdded.timeIntervalSinceNow > -7 * 24 * 3600
        case .highRated:
            return wallpaper.rating >= 4
        }
    }
}

enum RotationOrder: String, Codable, CaseIterable, Identifiable, Sendable {
    case sequential
    case shuffle
    case ratingWeighted

    var id: String { rawValue }

    var label: String {
        switch self {
        case .sequential: return L10n.t("按顺序")
        case .shuffle: return L10n.t("随机播放")
        case .ratingWeighted: return L10n.t("高星优先")
        }
    }

    var symbol: String {
        switch self {
        case .sequential: return "arrow.right"
        case .shuffle: return "shuffle"
        case .ratingWeighted: return "star"
        }
    }
}

// MARK: - 按时间段切换

enum TimeSlot: String, Codable, CaseIterable, Identifiable, Sendable {
    case morning
    case daytime
    case evening
    case night

    var id: String { rawValue }

    var label: String {
        switch self {
        case .morning: return L10n.t("清晨")
        case .daytime: return L10n.t("白天")
        case .evening: return L10n.t("傍晚")
        case .night: return L10n.t("夜间")
        }
    }

    /// 默认开始小时（24 小时制）：每个时段从自己的开始小时持续到下一个时段的开始小时。
    var defaultStartHour: Int {
        switch self {
        case .morning: return 5
        case .daytime: return 8
        case .evening: return 17
        case .night: return 20
        }
    }

    var symbol: String {
        switch self {
        case .morning: return "sunrise.fill"
        case .daytime: return "sun.max.fill"
        case .evening: return "sunset.fill"
        case .night: return "moon.stars.fill"
        }
    }

    static var defaultStartHours: [TimeSlot: Int] {
        var result: [TimeSlot: Int] = [:]
        for slot in allCases { result[slot] = slot.defaultStartHour }
        return result
    }

    /// 把自定义开始小时合并到默认值（缺省或越界时回退默认）。
    static func normalizedStartHours(_ custom: [TimeSlot: Int]) -> [TimeSlot: Int] {
        var result = defaultStartHours
        for (slot, hour) in custom {
            result[slot] = min(23, max(0, hour))
        }
        return result
    }

    /// 按开始小时排序后的时段列表。
    static func orderedSlots(startHours: [TimeSlot: Int]) -> [(slot: TimeSlot, start: Int)] {
        let hours = normalizedStartHours(startHours)
        let order: [TimeSlot: Int] = Dictionary(
            uniqueKeysWithValues: allCases.enumerated().map { ($0.element, $0.offset) }
        )
        return allCases
            .map { (slot: $0, start: hours[$0] ?? $0.defaultStartHour) }
            .sorted { lhs, rhs in
                if lhs.start == rhs.start {
                    return (order[lhs.slot] ?? 0) < (order[rhs.slot] ?? 0)
                }
                return lhs.start < rhs.start
            }
    }

    /// 当前时段：取开始小时不晚于当前小时的最后一个时段；凌晨在最早时段开始之前时归到跨夜的最后一个时段。
    static func current(for date: Date = Date(), calendar: Calendar = .current, startHours: [TimeSlot: Int] = [:]) -> TimeSlot {
        let hour = calendar.component(.hour, from: date)
        let ordered = orderedSlots(startHours: startHours)
        guard !ordered.isEmpty else { return .daytime }
        var result = ordered[ordered.count - 1].slot
        for entry in ordered where entry.start <= hour {
            result = entry.slot
        }
        return result
    }

    /// 某个时段的显示文本，例如「05:00 – 08:00」或跨夜的「20:00 – 次日 05:00」。
    static func rangeText(for slot: TimeSlot, startHours: [TimeSlot: Int] = [:]) -> String {
        let ordered = orderedSlots(startHours: startHours)
        guard let index = ordered.firstIndex(where: { $0.slot == slot }) else { return "" }
        let start = ordered[index].start
        let end = ordered[(index + 1) % ordered.count].start
        let startText = String(format: "%02d:00", start)
        let endText = String(format: "%02d:00", end)
        if end > start {
            return "\(startText) – \(endText)"
        }
        if end == start && ordered.count == 1 {
            return L10n.t("全天")
        }
        return L10n.t("%@ – 次日 %@", String(startText), String(endText))
    }
}
