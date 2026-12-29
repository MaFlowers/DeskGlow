import AppIntents
import Foundation

// MARK: - 错误定义

enum DeskGlowIntentError: Error, CustomLocalizedStringResourceConvertible {
    case stateNotReady
    case wallpaperNotFound(String)
    case sceneNotFound(String)

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .stateNotReady:
            return LocalizedStringResource(stringLiteral: L10n.t("DeskGlow is not ready yet. Please try again in a moment."))
        case .wallpaperNotFound(let name):
            return LocalizedStringResource(stringLiteral: L10n.t("No wallpaper matching \"%@\" was found in DeskGlow.", name))
        case .sceneNotFound(let name):
            return LocalizedStringResource(stringLiteral: L10n.t("No scene matching \"%@\" was found in DeskGlow.", name))
        }
    }
}

@MainActor
private func requireAppState() throws -> AppState {
    guard let state = AppServices.appState else {
        throw DeskGlowIntentError.stateNotReady
    }
    return state
}

// MARK: - 下一张

struct NextWallpaperIntent: AppIntent {
    static let title: LocalizedStringResource = "Next Wallpaper"
    static let description = IntentDescription("Switch the desktop to the next wallpaper in DeskGlow")
    static let openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        let state = try requireAppState()
        state.rotateNow()
        return .result()
    }
}

// MARK: - 上一张

struct PreviousWallpaperIntent: AppIntent {
    static let title: LocalizedStringResource = "Previous Wallpaper"
    static let description = IntentDescription("Switch back to the previous wallpaper in DeskGlow")
    static let openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        let state = try requireAppState()
        state.applyPreviousWallpaper()
        return .result()
    }
}

// MARK: - 随机一张

struct RandomWallpaperIntent: AppIntent {
    static let title: LocalizedStringResource = "Random Wallpaper"
    static let description = IntentDescription("Pick a random wallpaper from DeskGlow")
    static let openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        let state = try requireAppState()
        state.rotateRandom()
        return .result()
    }
}

// MARK: - 暂停 / 恢复动态壁纸

struct ToggleWallpaperPauseIntent: AppIntent {
    static let title: LocalizedStringResource = "Toggle Wallpaper Pause"
    static let description = IntentDescription("Pause or resume live wallpaper playback in DeskGlow")
    static let openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        let state = try requireAppState()
        state.togglePause()
        return .result()
    }
}

// MARK: - 按名称或 UUID 应用壁纸

struct ApplyWallpaperIntent: AppIntent {
    static let title: LocalizedStringResource = "Apply Wallpaper"
    static let description = IntentDescription("Apply a specific wallpaper from your DeskGlow library")
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Wallpaper Name", description: "Wallpaper name or UUID in DeskGlow")
    var wallpaperName: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let state = try requireAppState()
        let query = wallpaperName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { throw DeskGlowIntentError.wallpaperNotFound(wallpaperName) }

        let match: Wallpaper?
        if let uuid = UUID(uuidString: query), let byID = state.wallpaper(id: uuid) {
            match = byID
        } else {
            match = state.wallpapers.first { $0.shortName.compare(query, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
                ?? state.wallpapers.first { $0.name.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }

        guard let target = match else {
            throw DeskGlowIntentError.wallpaperNotFound(wallpaperName)
        }
        state.apply(target)
        return .result(dialog: IntentDialog(stringLiteral: L10n.t("已应用壁纸 %@", target.shortName)))
    }
}

// MARK: - 按名称切换场景

struct ApplySceneIntent: AppIntent {
    static let title: LocalizedStringResource = "Apply Scene"
    static let description = IntentDescription("Apply a saved DeskGlow scene")
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Scene Name", description: "Scene name in DeskGlow")
    var sceneName: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let state = try requireAppState()
        let query = sceneName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let scene = state.scenes.first(where: {
            $0.name.compare(query, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }) ?? state.scenes.first(where: {
            $0.name.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }) else {
            throw DeskGlowIntentError.sceneNotFound(sceneName)
        }
        state.applyScene(scene.id)
        return .result(dialog: IntentDialog(stringLiteral: L10n.t("已应用场景 %@", scene.name)))
    }
}

// MARK: - 系统快捷短语（App Shortcuts）

struct DeskGlowAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: NextWallpaperIntent(),
            phrases: [
                "Next wallpaper in \(.applicationName)",
                "Next wallpaper with \(.applicationName)"
            ],
            shortTitle: "Next Wallpaper",
            systemImageName: "forward.fill"
        )
        AppShortcut(
            intent: PreviousWallpaperIntent(),
            phrases: [
                "Previous wallpaper in \(.applicationName)",
                "Previous wallpaper with \(.applicationName)"
            ],
            shortTitle: "Previous Wallpaper",
            systemImageName: "backward.fill"
        )
        AppShortcut(
            intent: RandomWallpaperIntent(),
            phrases: [
                "Random wallpaper in \(.applicationName)",
                "Shuffle wallpaper in \(.applicationName)"
            ],
            shortTitle: "Random Wallpaper",
            systemImageName: "shuffle"
        )
        AppShortcut(
            intent: ToggleWallpaperPauseIntent(),
            phrases: [
                "Toggle wallpaper pause in \(.applicationName)",
                "Pause live wallpaper in \(.applicationName)"
            ],
            shortTitle: "Toggle Wallpaper Pause",
            systemImageName: "pause.circle.fill"
        )
    }
}
