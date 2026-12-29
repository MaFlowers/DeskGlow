import Foundation
import CoreGraphics

/// 持久化到 Application Support/DeskGlow/state.json 的应用状态。
struct PersistedState: Codable, Sendable {
    // 壁纸库与收藏
    var wallpapers: [Wallpaper] = []
    var favorites: Set<UUID> = []
    var excludedSources: Set<WallpaperSource> = []

    // 播放列表
    var playlists: [Playlist] = []
    var rotationPlaylistID: UUID?

    // 当前桌面
    var currentWallpaperID: UUID?
    var perScreenAssignments: [String: UUID] = [:]
    /// 独立显示器模式下「跟随主显示器」的屏幕 ID 集合
    var followMainDisplays: Set<String> = []
    var displayMode: DisplayMode = .mirror

    // 轮换与日程
    var rotationEnabled: Bool = false
    var rotationInterval: RotationInterval = .thirtyMinutes
    var rotationOrder: RotationOrder = .sequential
    var lastRotationDate: Date?
    var scheduleEnabled: Bool = false
    var scheduleWallpapers: [TimeSlot: UUID] = [:]
    /// 各时段的开始小时（24 小时制）；缺少的时段使用默认值
    var scheduleStartHours: [TimeSlot: Int] = TimeSlot.defaultStartHours

    // 播放与性能
    var pauseOnFullscreen: Bool = true
    var pauseOnBattery: Bool = true
    var pauseOnBatteryLockScreen: Bool = true
    var parallaxEnabled: Bool = false
    var glowEnabled: Bool = false
    var keepWallpaperOnQuit: Bool = true
    var playbackRate: Double = 1.0
    var stillFrame: Double = 1.0
    var parallaxStrength: ParallaxStrength = .standard
    var glowStrength: GlowStrength = .standard

    // 独立显示器：每屏轮换范围（屏幕 ID -> 播放列表 ID）
    var perDisplayRotationPlaylist: [String: UUID] = [:]
    // 壁纸填充方式与焦点
    var fillMode: WallpaperFillMode = .fill
    var fillFocus: FillFocus = .center
    // 图像调节参数（亮度、对比度、饱和度、色温、模糊）
    var adjustment: WallpaperAdjustment = .neutral
    // 锁屏时显示的静态壁纸（nil 表示不启用）
    var lockWallpaperID: UUID?
    // 按应用规则的「忽略应用」列表（bundleID）
    var ignoredAppBundleIDs: [String] = []
    // 按时间段：时段内使用的播放列表（优先于单张壁纸）
    var schedulePlaylists: [TimeSlot: UUID] = [:]
    // 周末（周六/周日）使用的播放列表（可空）
    var weekendPlaylistID: UUID?
    // 界面语言（"system" / "zh-Hans" / "en"）
    var appLanguage: String = "system"
    // 菜单栏图标旁显示当前壁纸名称
    var menuBarShowName: Bool = false
    // 菜单栏图标显示当前壁纸缩略图
    var menuBarShowThumbnail: Bool = false
    // 夜间时段给壁纸叠加轻微暗色
    var nightDimEnabled: Bool = false
    // 动态壁纸播放列表轮播：一个列表内的视频依次播放
    var videoPlaylistEnabled: Bool = false
    var videoPlaylistID: UUID?
    // 定时任务（任意时刻）
    var scheduledTasks: [ScheduledTask] = []
    /// 每个定时任务最近一次触发的标记（任务 ID -> 年-月-日-时:分），重启后不重复触发同一分钟
    var lastTaskTriggers: [UUID: String] = [:]
    // 文件夹订阅
    var folderSubscriptions: [FolderSubscription] = []
    // 使用统计
    var usageStats: [UUID: WallpaperUsage] = [:]
    // 按系统外观（浅色/深色）切换壁纸
    var appearanceWallpaper: AppearanceWallpaper = AppearanceWallpaper()
    // 上一张壁纸（用于「回到上一张」）
    var previousWallpaperID: UUID?
    // 视频壁纸循环区间（秒），nil 表示整段循环
    var videoLoopStart: Double?
    var videoLoopEnd: Double?
    /// 视频循环点淡入淡出过渡（默认开启 0.8 秒交叉淡化）
    var videoLoopTransitionEnabled: Bool = true
    var videoLoopTransitionDuration: Double = VideoLoopTransitionPlan.defaultDuration
    /// 动态范围偏好："automatic" 或 "sdr"
    var dynamicRangePreference: String = DynamicRangePreference.automatic.rawValue
    /// 缩略图缓存自动回收开关与容量上限（MB）
    var thumbnailCacheAutoCleanEnabled: Bool = true
    var thumbnailCacheLimitMB: Int = CacheMaintenancePolicy.defaultLimitMB
    var thumbnailCacheRemoveOrphans: Bool = true
    // 动态壁纸播放原声（默认静音）
    var videoAudioEnabled: Bool = false
    var videoVolume: Double = 0.5
    // 壁纸拼贴（2x2 网格）
    var collageEnabled: Bool = false
    var collageWallpaperIDs: [UUID] = []
    // 屏幕使用统计记录开始时间
    var usageTrackingStart: Date?
    // 壁纸库「未使用」筛选无状态；收藏置顶在 LibrarySort 中

    // 场景
    var scenes: [WallpaperScene] = []
    var currentSceneID: UUID?

    // 系统集成
    var launchAtLogin: Bool = false
    var showInMenuBar: Bool = true
    var showDockIcon: Bool = true
    var hotKeyEnabled: Bool = false
    var hasCompletedOnboarding: Bool = false
    var recentWallpaperIDs: [UUID] = []

    // 自定义快捷键
    var nextHotKey: HotKeyBinding = .nextDefault
    var pauseHotKey: HotKeyBinding = .pauseDefault
    var randomHotKey: HotKeyBinding = .randomDefault
    var openMainHotKey: HotKeyBinding = .openMainDefault
    var previousHotKey: HotKeyBinding = .previousDefault

    // 按应用自动切换
    var appRules: [AppWallpaperRule] = []

    init() {}

    init(
        wallpapers: [Wallpaper] = [],
        favorites: Set<UUID> = [],
        excludedSources: Set<WallpaperSource> = [],
        playlists: [Playlist] = [],
        rotationPlaylistID: UUID? = nil,
        currentWallpaperID: UUID? = nil,
        perScreenAssignments: [String: UUID] = [:],
        followMainDisplays: Set<String> = [],
        displayMode: DisplayMode = .mirror,
        rotationEnabled: Bool = false,
        rotationInterval: RotationInterval = .thirtyMinutes,
        rotationOrder: RotationOrder = .sequential,
        lastRotationDate: Date? = nil,
        scheduleEnabled: Bool = false,
        scheduleWallpapers: [TimeSlot: UUID] = [:],
        scheduleStartHours: [TimeSlot: Int] = TimeSlot.defaultStartHours,
        pauseOnFullscreen: Bool = true,
        pauseOnBattery: Bool = true,
        pauseOnBatteryLockScreen: Bool = true,
        parallaxEnabled: Bool = false,
        glowEnabled: Bool = false,
        keepWallpaperOnQuit: Bool = true,
        playbackRate: Double = 1.0,
        stillFrame: Double = 1.0,
        parallaxStrength: ParallaxStrength = .standard,
        glowStrength: GlowStrength = .standard,
        perDisplayRotationPlaylist: [String: UUID] = [:],
        fillMode: WallpaperFillMode = .fill,
        fillFocus: FillFocus = .center,
        adjustment: WallpaperAdjustment = .neutral,
        lockWallpaperID: UUID? = nil,
        ignoredAppBundleIDs: [String] = [],
        schedulePlaylists: [TimeSlot: UUID] = [:],
        weekendPlaylistID: UUID? = nil,
        appLanguage: String = "system",
        menuBarShowName: Bool = false,
        menuBarShowThumbnail: Bool = false,
        nightDimEnabled: Bool = false,
        videoPlaylistEnabled: Bool = false,
        videoPlaylistID: UUID? = nil,
        scheduledTasks: [ScheduledTask] = [],
        lastTaskTriggers: [UUID: String] = [:],
        folderSubscriptions: [FolderSubscription] = [],
        usageStats: [UUID: WallpaperUsage] = [:],
        appearanceWallpaper: AppearanceWallpaper = AppearanceWallpaper(),
        previousWallpaperID: UUID? = nil,
        videoLoopStart: Double? = nil,
        videoLoopEnd: Double? = nil,
        videoLoopTransitionEnabled: Bool = true,
        videoLoopTransitionDuration: Double = VideoLoopTransitionPlan.defaultDuration,
        dynamicRangePreference: String = DynamicRangePreference.automatic.rawValue,
        thumbnailCacheAutoCleanEnabled: Bool = true,
        thumbnailCacheLimitMB: Int = CacheMaintenancePolicy.defaultLimitMB,
        thumbnailCacheRemoveOrphans: Bool = true,
        videoAudioEnabled: Bool = false,
        videoVolume: Double = 0.5,
        collageEnabled: Bool = false,
        collageWallpaperIDs: [UUID] = [],
        usageTrackingStart: Date? = nil,
        scenes: [WallpaperScene] = [],
        currentSceneID: UUID? = nil,
        launchAtLogin: Bool = false,
        showInMenuBar: Bool = true,
        showDockIcon: Bool = true,
        hotKeyEnabled: Bool = false,
        hasCompletedOnboarding: Bool = false,
        recentWallpaperIDs: [UUID] = [],
        nextHotKey: HotKeyBinding = .nextDefault,
        pauseHotKey: HotKeyBinding = .pauseDefault,
        randomHotKey: HotKeyBinding = .randomDefault,
        openMainHotKey: HotKeyBinding = .openMainDefault,
        previousHotKey: HotKeyBinding = .previousDefault,
        appRules: [AppWallpaperRule] = []
    ) {
        self.wallpapers = wallpapers
        self.favorites = favorites
        self.excludedSources = excludedSources
        self.playlists = playlists
        self.rotationPlaylistID = rotationPlaylistID
        self.currentWallpaperID = currentWallpaperID
        self.perScreenAssignments = perScreenAssignments
        self.displayMode = displayMode
        self.rotationEnabled = rotationEnabled
        self.rotationInterval = rotationInterval
        self.rotationOrder = rotationOrder
        self.lastRotationDate = lastRotationDate
        self.scheduleEnabled = scheduleEnabled
        self.scheduleWallpapers = scheduleWallpapers
        self.scheduleStartHours = scheduleStartHours
        self.followMainDisplays = followMainDisplays
        self.pauseOnFullscreen = pauseOnFullscreen
        self.pauseOnBattery = pauseOnBattery
        self.pauseOnBatteryLockScreen = pauseOnBatteryLockScreen
        self.parallaxEnabled = parallaxEnabled
        self.glowEnabled = glowEnabled
        self.keepWallpaperOnQuit = keepWallpaperOnQuit
        self.playbackRate = playbackRate
        self.stillFrame = stillFrame
        self.parallaxStrength = parallaxStrength
        self.glowStrength = glowStrength
        self.perDisplayRotationPlaylist = perDisplayRotationPlaylist
        self.fillMode = fillMode
        self.fillFocus = fillFocus
        self.adjustment = adjustment
        self.lockWallpaperID = lockWallpaperID
        self.ignoredAppBundleIDs = ignoredAppBundleIDs
        self.schedulePlaylists = schedulePlaylists
        self.weekendPlaylistID = weekendPlaylistID
        self.appLanguage = appLanguage
        self.menuBarShowName = menuBarShowName
        self.menuBarShowThumbnail = menuBarShowThumbnail
        self.nightDimEnabled = nightDimEnabled
        self.videoPlaylistEnabled = videoPlaylistEnabled
        self.videoPlaylistID = videoPlaylistID
        self.scheduledTasks = scheduledTasks
        self.lastTaskTriggers = lastTaskTriggers
        self.folderSubscriptions = folderSubscriptions
        self.usageStats = usageStats
        self.appearanceWallpaper = appearanceWallpaper
        self.previousWallpaperID = previousWallpaperID
        self.videoLoopStart = videoLoopStart
        self.videoLoopEnd = videoLoopEnd
        self.videoLoopTransitionEnabled = videoLoopTransitionEnabled
        self.videoLoopTransitionDuration = VideoLoopTransitionPlan.clampedDuration(videoLoopTransitionDuration)
        self.dynamicRangePreference = DynamicRangePreference(rawValue: dynamicRangePreference)?.rawValue ?? DynamicRangePreference.automatic.rawValue
        self.thumbnailCacheAutoCleanEnabled = thumbnailCacheAutoCleanEnabled
        self.thumbnailCacheLimitMB = CacheMaintenancePolicy.clampedLimitMB(thumbnailCacheLimitMB)
        self.thumbnailCacheRemoveOrphans = thumbnailCacheRemoveOrphans
        self.videoAudioEnabled = videoAudioEnabled
        self.videoVolume = videoVolume
        self.collageEnabled = collageEnabled
        self.collageWallpaperIDs = collageWallpaperIDs
        self.usageTrackingStart = usageTrackingStart
        self.scenes = scenes
        self.currentSceneID = currentSceneID
        self.launchAtLogin = launchAtLogin
        self.showInMenuBar = showInMenuBar
        self.showDockIcon = showDockIcon
        self.hotKeyEnabled = hotKeyEnabled
        self.hasCompletedOnboarding = hasCompletedOnboarding
        self.recentWallpaperIDs = recentWallpaperIDs
        self.nextHotKey = nextHotKey
        self.pauseHotKey = pauseHotKey
        self.randomHotKey = randomHotKey
        self.openMainHotKey = openMainHotKey
        self.previousHotKey = previousHotKey
        self.appRules = appRules
    }

    private enum CodingKeys: String, CodingKey {
        case wallpapers, favorites, excludedSources, playlists, rotationPlaylistID
        case currentWallpaperID, perScreenAssignments, followMainDisplays, displayMode
        case rotationEnabled, rotationInterval, rotationOrder, lastRotationDate
        case scheduleEnabled, scheduleWallpapers, scheduleStartHours
        case pauseOnFullscreen, pauseOnBattery, pauseOnBatteryLockScreen
        case parallaxEnabled, glowEnabled, keepWallpaperOnQuit
        case playbackRate, stillFrame, parallaxStrength, glowStrength
        case perDisplayRotationPlaylist, scenes, currentSceneID
        case fillMode, fillFocus, adjustment, lockWallpaperID, ignoredAppBundleIDs, schedulePlaylists, weekendPlaylistID
        case appLanguage, menuBarShowName, menuBarShowThumbnail, nightDimEnabled, videoPlaylistEnabled, videoPlaylistID
        case scheduledTasks, lastTaskTriggers, folderSubscriptions, usageStats, appearanceWallpaper
        case previousWallpaperID, videoLoopStart, videoLoopEnd
        case videoLoopTransitionEnabled, videoLoopTransitionDuration, dynamicRangePreference
        case thumbnailCacheAutoCleanEnabled, thumbnailCacheLimitMB, thumbnailCacheRemoveOrphans
        case videoAudioEnabled, videoVolume, collageEnabled, collageWallpaperIDs
        case usageTrackingStart
        case launchAtLogin, showInMenuBar, showDockIcon, hotKeyEnabled, hasCompletedOnboarding
        case recentWallpaperIDs
        case nextHotKey, pauseHotKey, randomHotKey, openMainHotKey, previousHotKey, appRules
    }

    /// 兼容旧版本 state.json：缺少的字段回退到默认值，而不是让整份状态解码失败。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // 仍允许只含少数字段的早期配置，但不能把任意 JSON 对象当成空白配置。
        guard !c.allKeys.isEmpty else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "缺少 DeskGlow 配置字段"))
        }
        wallpapers = try c.decodeIfPresent([Wallpaper].self, forKey: .wallpapers) ?? []
        var seenIDs = Set<UUID>()
        var seenSources = Set<WallpaperSource>()
        wallpapers = wallpapers.filter { item in
            guard !seenIDs.contains(item.id), !seenSources.contains(item.source) else { return false }
            seenIDs.insert(item.id)
            seenSources.insert(item.source)
            return true
        }
        excludedSources = try c.decodeIfPresent(Set<WallpaperSource>.self, forKey: .excludedSources) ?? []
        favorites = try c.decodeIfPresent(Set<UUID>.self, forKey: .favorites) ?? []
        playlists = try c.decodeIfPresent([Playlist].self, forKey: .playlists) ?? []
        rotationPlaylistID = try c.decodeIfPresent(UUID.self, forKey: .rotationPlaylistID)
        currentWallpaperID = try c.decodeIfPresent(UUID.self, forKey: .currentWallpaperID)
        perScreenAssignments = try c.decodeIfPresent([String: UUID].self, forKey: .perScreenAssignments) ?? [:]
        followMainDisplays = try c.decodeIfPresent(Set<String>.self, forKey: .followMainDisplays) ?? []
        displayMode = try c.decodeIfPresent(DisplayMode.self, forKey: .displayMode) ?? .mirror
        rotationEnabled = try c.decodeIfPresent(Bool.self, forKey: .rotationEnabled) ?? false
        rotationInterval = try c.decodeIfPresent(RotationInterval.self, forKey: .rotationInterval) ?? .thirtyMinutes
        rotationOrder = try c.decodeIfPresent(RotationOrder.self, forKey: .rotationOrder) ?? .sequential
        lastRotationDate = try c.decodeIfPresent(Date.self, forKey: .lastRotationDate)
        scheduleEnabled = try c.decodeIfPresent(Bool.self, forKey: .scheduleEnabled) ?? false
        scheduleWallpapers = try c.decodeIfPresent([TimeSlot: UUID].self, forKey: .scheduleWallpapers) ?? [:]
        let decodedStartHours = try c.decodeIfPresent([TimeSlot: Int].self, forKey: .scheduleStartHours) ?? [:]
        scheduleStartHours = TimeSlot.normalizedStartHours(decodedStartHours)
        pauseOnFullscreen = try c.decodeIfPresent(Bool.self, forKey: .pauseOnFullscreen) ?? true
        pauseOnBattery = try c.decodeIfPresent(Bool.self, forKey: .pauseOnBattery) ?? true
        pauseOnBatteryLockScreen = try c.decodeIfPresent(Bool.self, forKey: .pauseOnBatteryLockScreen) ?? true
        parallaxEnabled = try c.decodeIfPresent(Bool.self, forKey: .parallaxEnabled) ?? false
        glowEnabled = try c.decodeIfPresent(Bool.self, forKey: .glowEnabled) ?? false
        keepWallpaperOnQuit = try c.decodeIfPresent(Bool.self, forKey: .keepWallpaperOnQuit) ?? true
        playbackRate = VideoPlaybackRate.closest(try c.decodeIfPresent(Double.self, forKey: .playbackRate) ?? 1.0).rawValue
        stillFrame = VideoStillFrame.closest(try c.decodeIfPresent(Double.self, forKey: .stillFrame) ?? 1.0).rawValue
        parallaxStrength = try c.decodeIfPresent(ParallaxStrength.self, forKey: .parallaxStrength) ?? .standard
        glowStrength = try c.decodeIfPresent(GlowStrength.self, forKey: .glowStrength) ?? .standard
        perDisplayRotationPlaylist = try c.decodeIfPresent([String: UUID].self, forKey: .perDisplayRotationPlaylist) ?? [:]
        fillMode = try c.decodeIfPresent(WallpaperFillMode.self, forKey: .fillMode) ?? .fill
        fillFocus = try c.decodeIfPresent(FillFocus.self, forKey: .fillFocus) ?? .center
        adjustment = (try c.decodeIfPresent(WallpaperAdjustment.self, forKey: .adjustment) ?? .neutral).normalized
        lockWallpaperID = try c.decodeIfPresent(UUID.self, forKey: .lockWallpaperID)
        ignoredAppBundleIDs = try c.decodeIfPresent([String].self, forKey: .ignoredAppBundleIDs) ?? []
        schedulePlaylists = try c.decodeIfPresent([TimeSlot: UUID].self, forKey: .schedulePlaylists) ?? [:]
        weekendPlaylistID = try c.decodeIfPresent(UUID.self, forKey: .weekendPlaylistID)
        appLanguage = try c.decodeIfPresent(String.self, forKey: .appLanguage) ?? "system"
        menuBarShowName = try c.decodeIfPresent(Bool.self, forKey: .menuBarShowName) ?? false
        menuBarShowThumbnail = try c.decodeIfPresent(Bool.self, forKey: .menuBarShowThumbnail) ?? false
        nightDimEnabled = try c.decodeIfPresent(Bool.self, forKey: .nightDimEnabled) ?? false
        videoPlaylistEnabled = try c.decodeIfPresent(Bool.self, forKey: .videoPlaylistEnabled) ?? false
        videoPlaylistID = try c.decodeIfPresent(UUID.self, forKey: .videoPlaylistID)
        scheduledTasks = try c.decodeIfPresent([ScheduledTask].self, forKey: .scheduledTasks) ?? []
        lastTaskTriggers = try c.decodeIfPresent([UUID: String].self, forKey: .lastTaskTriggers) ?? [:]
        folderSubscriptions = try c.decodeIfPresent([FolderSubscription].self, forKey: .folderSubscriptions) ?? []
        usageStats = try c.decodeIfPresent([UUID: WallpaperUsage].self, forKey: .usageStats) ?? [:]
        appearanceWallpaper = try c.decodeIfPresent(AppearanceWallpaper.self, forKey: .appearanceWallpaper) ?? AppearanceWallpaper()
        previousWallpaperID = try c.decodeIfPresent(UUID.self, forKey: .previousWallpaperID)
        videoLoopStart = try c.decodeIfPresent(Double.self, forKey: .videoLoopStart)
        videoLoopEnd = try c.decodeIfPresent(Double.self, forKey: .videoLoopEnd)
        if let end = videoLoopEnd, end > 0, end <= Double(Int32.max), end > max(0, videoLoopStart ?? 0) {
            videoLoopStart = max(0, videoLoopStart ?? 0)
        } else {
            videoLoopStart = nil
            videoLoopEnd = nil
        }
        videoLoopTransitionEnabled = try c.decodeIfPresent(Bool.self, forKey: .videoLoopTransitionEnabled) ?? true
        dynamicRangePreference = DynamicRangePreference(rawValue: (try c.decodeIfPresent(String.self, forKey: .dynamicRangePreference)) ?? "")?.rawValue ?? DynamicRangePreference.automatic.rawValue
        thumbnailCacheAutoCleanEnabled = try c.decodeIfPresent(Bool.self, forKey: .thumbnailCacheAutoCleanEnabled) ?? true
        thumbnailCacheLimitMB = CacheMaintenancePolicy.clampedLimitMB(
            try c.decodeIfPresent(Int.self, forKey: .thumbnailCacheLimitMB) ?? CacheMaintenancePolicy.defaultLimitMB
        )
        thumbnailCacheRemoveOrphans = try c.decodeIfPresent(Bool.self, forKey: .thumbnailCacheRemoveOrphans) ?? true
        videoLoopTransitionDuration = VideoLoopTransitionPlan.clampedDuration(
            try c.decodeIfPresent(Double.self, forKey: .videoLoopTransitionDuration) ?? VideoLoopTransitionPlan.defaultDuration
        )
        videoAudioEnabled = try c.decodeIfPresent(Bool.self, forKey: .videoAudioEnabled) ?? false
        videoVolume = min(1, max(0, try c.decodeIfPresent(Double.self, forKey: .videoVolume) ?? 0.5))
        collageEnabled = try c.decodeIfPresent(Bool.self, forKey: .collageEnabled) ?? false
        collageWallpaperIDs = try c.decodeIfPresent([UUID].self, forKey: .collageWallpaperIDs) ?? []
        usageTrackingStart = try c.decodeIfPresent(Date.self, forKey: .usageTrackingStart)
        scenes = try c.decodeIfPresent([WallpaperScene].self, forKey: .scenes) ?? []
        currentSceneID = try c.decodeIfPresent(UUID.self, forKey: .currentSceneID)
        launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false
        showInMenuBar = try c.decodeIfPresent(Bool.self, forKey: .showInMenuBar) ?? true
        showDockIcon = try c.decodeIfPresent(Bool.self, forKey: .showDockIcon) ?? true
        if !showDockIcon && !showInMenuBar { showInMenuBar = true }
        hotKeyEnabled = try c.decodeIfPresent(Bool.self, forKey: .hotKeyEnabled) ?? false
        hasCompletedOnboarding = try c.decodeIfPresent(Bool.self, forKey: .hasCompletedOnboarding) ?? false
        recentWallpaperIDs = try c.decodeIfPresent([UUID].self, forKey: .recentWallpaperIDs) ?? []
        nextHotKey = try c.decodeIfPresent(HotKeyBinding.self, forKey: .nextHotKey) ?? .nextDefault
        pauseHotKey = try c.decodeIfPresent(HotKeyBinding.self, forKey: .pauseHotKey) ?? .pauseDefault
        randomHotKey = try c.decodeIfPresent(HotKeyBinding.self, forKey: .randomHotKey) ?? .randomDefault
        openMainHotKey = try c.decodeIfPresent(HotKeyBinding.self, forKey: .openMainHotKey) ?? .openMainDefault
        previousHotKey = try c.decodeIfPresent(HotKeyBinding.self, forKey: .previousHotKey) ?? .previousDefault
        let bindings = [nextHotKey, pauseHotKey, randomHotKey, openMainHotKey, previousHotKey]
        if !bindings.allSatisfy(\.isValid) || Set(bindings).count != bindings.count {
            hotKeyEnabled = false
            nextHotKey = .nextDefault
            pauseHotKey = .pauseDefault
            randomHotKey = .randomDefault
            openMainHotKey = .openMainDefault
            previousHotKey = .previousDefault
        }
        appRules = try c.decodeIfPresent([AppWallpaperRule].self, forKey: .appRules) ?? []
        playlists = playlists.uniqued(by: \.id)
        scenes = scenes.uniqued(by: \.id)
        appRules = appRules.uniqued(by: \.id)
        ignoredAppBundleIDs = ignoredAppBundleIDs.filter { !$0.isEmpty }.uniqued(by: \.self)
        scheduledTasks = scheduledTasks.uniqued(by: \.id).map {
            ScheduledTask(id: $0.id, hour: $0.hour, minute: $0.minute, wallpaperID: $0.wallpaperID,
                          playlistID: $0.playlistID, isEnabled: $0.isEnabled)
        }
        usageStats = usageStats.mapValues {
            WallpaperUsage(count: max(0, $0.count), totalSeconds: min(1e12, max(0, $0.totalSeconds)))
        }
        folderSubscriptions = folderSubscriptions.uniqued(by: \.id).uniqued(by: \.path)
        recentWallpaperIDs = Array(recentWallpaperIDs.uniqued(by: \.self).prefix(WallpaperRules.recentLimit))
    }
}

private extension Array {
    func uniqued<Key: Hashable>(by key: KeyPath<Element, Key>) -> [Element] {
        var seen = Set<Key>()
        return filter { seen.insert($0[keyPath: key]).inserted }
    }
}

struct Playlist: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var name: String
    var wallpaperIDs: [UUID]
    var createdAt: Date
    /// 播放列表备注（可选）
    var note: String = ""

    init(id: UUID = UUID(), name: String, wallpaperIDs: [UUID] = [], createdAt: Date = Date(), note: String = "") {
        self.id = id
        self.name = name
        self.wallpaperIDs = wallpaperIDs
        self.createdAt = createdAt
        self.note = note
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, wallpaperIDs, createdAt, note
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? L10n.t("播放列表")
        wallpaperIDs = (try c.decodeIfPresent([UUID].self, forKey: .wallpaperIDs) ?? []).uniqued(by: \.self)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
    }
}

extension TimeSlot: CodingKeyRepresentable {
    var codingKey: CodingKey {
        AnyCodingKey(stringValue: rawValue)!
    }

    init?<T: CodingKey>(codingKey: T) {
        self.init(rawValue: codingKey.stringValue)
    }
}

struct AnyCodingKey: CodingKey {
    var stringValue: String
    var intValue: Int?

    init?(stringValue: String) {
        self.stringValue = stringValue
        self.intValue = nil
    }

    init?(intValue: Int) {
        self.stringValue = String(intValue)
        self.intValue = intValue
    }
}
