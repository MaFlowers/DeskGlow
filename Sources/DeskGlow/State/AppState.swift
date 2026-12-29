import AppKit
import AVFoundation
import Carbon.HIToolbox
import Combine
import CoreGraphics
import SwiftUI

enum SidebarSection: Hashable, Identifiable {
    case library
    case current
    case playlists
    case settings

    var id: String {
        switch self {
        case .library: return "library"
        case .current: return "current"
        case .playlists: return "playlists"
        case .settings: return "settings"
        }
    }

    var title: String {
        switch self {
        case .library: return L10n.t("sidebar.library")
        case .current: return L10n.t("sidebar.current")
        case .playlists: return L10n.t("sidebar.playlists")
        case .settings: return L10n.t("sidebar.settings")
        }
    }

    var symbol: String {
        switch self {
        case .library: return "photo.on.rectangle.angled"
        case .current: return "display"
        case .playlists: return "music.note.list"
        case .settings: return "gearshape"
        }
    }
}

@MainActor
final class AppState: ObservableObject {

    @Published var wallpapers: [Wallpaper] = [] {
        didSet { catalog = LibraryCatalog(wallpapers) }
    }

    @Published var excludedSources: Set<WallpaperSource> = []

    @Published var favorites: Set<UUID> = []

    @Published var playlists: [Playlist] = []

    @Published var rotationPlaylistID: UUID?

    @Published var currentWallpaperID: UUID?

    @Published var perScreenAssignments: [String: UUID] = [:]

    @Published var followMainDisplays: Set<String> = []

    @Published var displayMode: DisplayMode = .mirror

    @Published var rotationEnabled: Bool = false

    @Published var rotationInterval: RotationInterval = .thirtyMinutes

    @Published var rotationOrder: RotationOrder = .sequential

    @Published var lastRotationDate: Date?

    @Published var scheduleEnabled: Bool = false

    @Published var scheduleWallpapers: [TimeSlot: UUID] = [:]

    @Published var scheduleStartHours: [TimeSlot: Int] = TimeSlot.defaultStartHours

    @Published var pauseOnFullscreen: Bool = true

    @Published var pauseOnBattery: Bool = true

    @Published var pauseOnBatteryLockScreen: Bool = true

    @Published var parallaxEnabled: Bool = false

    @Published var glowEnabled: Bool = false

    @Published var keepWallpaperOnQuit: Bool = true

    @Published var playbackRate: Double = 1.0

    @Published var stillFrame: Double = 1.0

    @Published var parallaxStrength: ParallaxStrength = .standard

    @Published var glowStrength: GlowStrength = .standard

    @Published var perDisplayRotationPlaylist: [String: UUID] = [:]

    @Published var scenes: [WallpaperScene] = []

    @Published var currentSceneID: UUID?

    @Published var fillMode: WallpaperFillMode = .fill

    @Published var fillFocus: FillFocus = .center

    @Published var adjustment: WallpaperAdjustment = .neutral

    @Published var lockWallpaperID: UUID?

    @Published var ignoredAppBundleIDs: [String] = []

    @Published var schedulePlaylists: [TimeSlot: UUID] = [:]

    @Published var weekendPlaylistID: UUID?

    @Published var menuBarShowName: Bool = false

    @Published var appLanguage: String = "system"
    @Published var menuBarShowThumbnail: Bool = false

    @Published var nightDimEnabled: Bool = false

    @Published var videoPlaylistEnabled: Bool = false

    @Published var videoPlaylistID: UUID?

    @Published var scheduledTasks: [ScheduledTask] = []

    @Published var folderSubscriptions: [FolderSubscription] = []

    @Published var usageStats: [UUID: WallpaperUsage] = [:]

    @Published var appearanceWallpaper: AppearanceWallpaper = AppearanceWallpaper()

    @Published var previousWallpaperID: UUID?

    @Published var videoLoopStart: Double?

    @Published var videoLoopEnd: Double?

    @Published var videoLoopTransitionEnabled: Bool = true

    @Published var videoLoopTransitionDuration: Double = VideoLoopTransitionPlan.defaultDuration

    @Published var dynamicRangePreference: DynamicRangePreference = .automatic
    /// 缩略图缓存自动回收设置（D3）
    @Published var thumbnailCacheAutoCleanEnabled: Bool = true
    @Published var thumbnailCacheLimitMB: Int = CacheMaintenancePolicy.defaultLimitMB
    @Published var thumbnailCacheRemoveOrphans: Bool = true

    @Published var videoAudioEnabled: Bool = false

    @Published var videoVolume: Double = 0.5

    @Published var collageEnabled: Bool = false

    @Published var collageWallpaperIDs: [UUID] = []

    @Published var isSystemDark: Bool = false

    @Published var launchAtLogin: Bool = false

    @Published var showInMenuBar: Bool = true

    @Published var showDockIcon: Bool = true

    @Published var hotKeyEnabled: Bool = false

    @Published var hasCompletedOnboarding: Bool = false

    @Published var nextHotKey: HotKeyBinding = .nextDefault

    @Published var pauseHotKey: HotKeyBinding = .pauseDefault

    @Published var randomHotKey: HotKeyBinding = .randomDefault

    @Published var openMainHotKey: HotKeyBinding = .openMainDefault

    @Published var previousHotKey: HotKeyBinding = .previousDefault

    @Published var appRules: [AppWallpaperRule] = []

    @Published var appRuleWallpaper: Wallpaper?
    /// 播放器进度只供界面和时长统计使用，不写入配置或覆盖每屏分配。
    @Published var playingVideoIDs: [String: UUID] = [:]

    var appRuleOverlaySignature: String = ""

    @Published var displays: [DisplayInfo] = []

    @Published var isFullscreenAppActive: Bool = false

    @Published var isOnBattery: Bool = false

    @Published var isManuallyPaused: Bool = false

    @Published var isScreenLocked: Bool = false

    @Published var recentWallpaperIDs: [UUID] = []

    @Published var hotKeyConflict: Bool = false

    @Published var brokenWallpaperIDs: Set<UUID> = []

    @Published var selectedWallpaperID: UUID?
    @Published var requestedPreviewID: UUID?

    @Published var focusedDisplayID: String?

    @Published var sidebarSection: SidebarSection = .library

    @Published var libraryFilter: LibraryFilter = .all

    enum ToastKind { case success, info, warning }
    @Published var toastKind: ToastKind = .info
    @Published var toastMessage: String?
    var deferredNotice: (message: String, kind: ToastKind)?

    @Published var toastActionTitle: String?

    @Published var toastAction: (() -> Void)?

    @Published var isImporting = false

    let library: WallpaperLibrary
    private(set) var isRunning = false

    let stateStore: StateStore

    let thumbnails: ThumbnailProvider
    let thumbnailCacheManager: ThumbnailCacheManager
    var lastSilentCacheCleanAt: Date?

    let windowManager = WallpaperWindowManager()

    let systemMonitor = SystemMonitor()

    let systemDesktop: SystemDesktopManager

    private let displayObserver = DisplayObserver()

    var cancellables = Set<AnyCancellable>()

    var rotationTimer: Timer?

    var scheduleTimer: Timer?

    let libraryWatcher = FileTreeWatcher()
    let subscriptionWatcher = FileTreeWatcher()
    var libraryTask: Task<Void, Never>?
    var pendingLibraryWork = LibraryWork()
    @Published var isScanningLibrary = false
    var subscriptionSyncWorkItem: DispatchWorkItem?
    var rescanWorkItem: DispatchWorkItem?

    var toastWorkItem: DispatchWorkItem?

    var workspaceObservers: [NSObjectProtocol] = []

    var distributedObservers: [NSObjectProtocol] = []
    var clockObservers: [NSObjectProtocol] = []

    var pendingSave: DispatchWorkItem?

    var libraryGeneration = 0

    var usageTrackingStart: Date?

    var lastTaskTrigger: [UUID: String] = [:]

    var smartFocusCache: [UUID: FillFocus] = [:]

    var isLoaded = false

    var initialStateOutcome: StateStore.LoadOutcome = .fresh

    var pendingStateNotice: StateNotice?

    struct StateNotice {
        let title: String
        let detail: String
    }

    // MARK: - 初始化
    /// 仅构造本地服务。预览和集成测试使用独立目录，不接管桌面或注册全局监听。
    init(library: WallpaperLibrary) {
        self.library = library
        library.ensureDirectories()
        stateStore = StateStore(rootURL: library.rootURL)
        let cacheManager = ThumbnailCacheManager(cacheURL: library.cacheURL)
        thumbnailCacheManager = cacheManager
        thumbnails = ThumbnailProvider(cacheURL: library.cacheURL, cacheManager: cacheManager)
        systemDesktop = SystemDesktopManager(rootURL: library.rootURL)
    }

    convenience init() {
        self.init(library: WallpaperLibrary())
        isRunning = true
        // 只读一次状态文件：先恢复界面语言，再加载状态（toast 等文案会用当前语言）
        let outcome = stateStore.load()
        initialStateOutcome = outcome
        switch outcome {
        case .loaded(let decoded), .recovered(let decoded, _, _):
            L10n.setLanguage(AppLanguage(rawValue: decoded.appLanguage) ?? .system)
        case .fresh, .corrupt:
            L10n.setLanguage(.system)
        }
        displays = DisplayInfo.current()
        focusedDisplayID = mainDisplayID
        loadState()
        isSystemDark = AppState.detectDarkAppearance()
        systemDesktop.stillFrameOffset = stillFrame
        // 以系统登录项的真实状态为准，避免状态文件与实际注册不一致
        let loginEnabled = LoginItemManager.isEnabled
        if launchAtLogin != loginEnabled {
            launchAtLogin = loginEnabled
        }
        isScreenLocked = AppState.currentScreenLocked()
        windowManager.onLoadFailure = { [weak self] wallpaper, failure in
            self?.handleWallpaperLoadFailure(wallpaper, failure)
        }
        windowManager.onPlaylistAdvance = { [weak self] displayID, id in
            self?.videoDidAdvance(displayID: displayID, id: id)
        }
        windowManager.onLoadSuccess = { [weak self] id in
            self?.brokenWallpaperIDs.remove(id)
        }
        systemDesktop.onFailure = { [weak self] in
            self?.scheduleToast(L10n.t("系统桌面同步失败，请检查壁纸文件和访问权限"), kind: .warning)
        }
        bindSystemMonitor()
        bindNotifications()
        setupHotKeys()
        updateSystemIntegration()
        refreshDesktop()
        updateAppRuleOverride()
        startTimers()
        watchLibraryDirectory()
        refreshSubscriptionWatchers()
        presentPendingStateNotice()
    }

    private(set) var catalog = LibraryCatalog([])
    var wallpaperIndex: [UUID: Wallpaper] { catalog.byID }

    static let saveQueue = DispatchQueue(label: "DeskGlow.StateSave", qos: .utility)

    // MARK: - 配置导出 / 导入 / 备份恢复
    struct ConfigBundle: Codable {
        var format: String = "deskglow-config"
        var formatVersion: Int = 1
        var exportedAt: Date = Date()
        var appVersion: String = AppInfo.version
        var state: PersistedState
    }

    // MARK: - 桌面刷新
    // MARK: - 主色调提取与补算
    var colorExtractionInFlight = false

    var colorExtractionAttempted: Set<UUID> = []

    @Published var isExtractingColors = false

    @Published var lastAppliedScheduleSlot: TimeSlot?

    var lastScheduleDay: Date?
    var lastRuleHour: Int = -1
    var isSleeping = false
    var isSessionInactive = false
    @Published var appearanceOverrideSuspended = false
    var usageTrackingIDs: Set<UUID> = []

    var onOpenMainWindow: (() -> Void)?
}
