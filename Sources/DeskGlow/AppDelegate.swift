import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var appState: AppState?
    private var mainWindowController: MainWindowController?
    private var menuBarController: MenuBarController?
    private var pendingOpenURLs: [URL] = []
    private var waitingForDesktop = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        let state = AppState()
        MainMenuBuilder.install()
        appState = state
        AppServices.appState = state
        state.onOpenMainWindow = { [weak self] in
            self?.openMainWindow()
        }

        let windowController = MainWindowController(appState: state)
        mainWindowController = windowController
        menuBarController = MenuBarController(appState: state) { [weak self] section in
            self?.openMainWindow(section: section)
        }

        if Self.isBackgroundIntentLaunch {
            // 快捷指令后台执行动作：仅恢复桌面，不弹出主窗口或抢占前台焦点
            NSApp.setActivationPolicy(.accessory)
        } else {
            windowController.show()
            activateApp()
        }
        // Finder 与 URL Scheme 在冷启动时可先于 didFinishLaunching 到达。
        if !pendingOpenURLs.isEmpty {
            let urls = pendingOpenURLs
            pendingOpenURLs.removeAll()
            application(NSApp, open: urls)
        }

        // 关闭 SwiftUI 自动创建的空「设置」窗口（真正的设置页在 AppKit 主窗口内）
        DispatchQueue.main.async {
            Self.closePlaceholderWindows()
            Self.ensureMainMenu()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            Self.closePlaceholderWindows()
            Self.ensureMainMenu()
        }
    }

    /// 判断本次启动是否由 AppIntents 快捷指令以后台方式触发（用于避免弹出主窗口打扰用户）。
    private static var isBackgroundIntentLaunch: Bool {
        let env = ProcessInfo.processInfo.environment
        for key in [
            "APP_INTENTS_BACKGROUND_LAUNCH",
            "LN_ACTION_EXECUTION",
            "IN_APP_INTENT_EXECUTION",
            "SHORTCUTS_INTENT_EXECUTION",
            "__IN_DONATE_INTENT__"
        ] where env[key] != nil {
            return true
        }
        return ProcessInfo.processInfo.arguments.contains { arg in
            arg.contains("AppIntent") || arg.contains("LNAction") || arg.contains("shortcut-identifier")
        }
    }

    /// SwiftUI 会在启动后用自己的默认菜单覆盖 AppKit 主菜单，这里在启动完成后重新安装一次。
    private static func ensureMainMenu() {
        // 用标识符判断是否已安装我们自己的菜单，避免依赖随语言变化的标题文案
        let installed = NSApp.mainMenu?.items.contains { $0.identifier == MainMenuBuilder.desktopMenuIdentifier } ?? false
        if !installed {
            MainMenuBuilder.install()
        }
    }

    /// 关闭不属于主窗口的空占位窗口（SwiftUI Settings 场景自动创建的窗口）。
    private static func closePlaceholderWindows() {
        for window in NSApp.windows {
            let title = window.title
            if title == "DeskGlow设置" || title == "DeskGlow Settings" || (title == "DeskGlow" && window.contentView?.subviews.isEmpty == true) {
                window.isReleasedWhenClosed = false
                window.orderOut(nil)
            }
        }
    }

    // MARK: - 供应用菜单 / 菜单栏面板调用

    func openMainWindow(section: SidebarSection? = nil) {
        appState?.updateSystemIntegration()
        if let section {
            appState?.sidebarSection = section
        }
        mainWindowController?.show()
        activateApp()
    }

    func importFromPanel() {
        appState?.importFromPanel()
    }

    func rotateNow() {
        appState?.rotateNow()
    }

    func togglePause() {
        appState?.togglePause()
    }

    func toggleRotation() {
        guard let appState else { return }
        appState.setRotationEnabled(!appState.rotationEnabled)
    }

    func toggleSchedule() {
        guard let appState else { return }
        appState.setScheduleEnabled(!appState.scheduleEnabled)
    }

    // MARK: - 菜单动作

    @objc func importWallpaperFromMenu(_ sender: Any?) {
        importFromPanel()
    }

    @objc func importFromPasteboard(_ sender: Any?) {
        appState?.importFromPasteboard()
    }

    @objc func openSettings(_ sender: Any?) {
        openMainWindow(section: .settings)
    }

    @objc func showLibrary(_ sender: Any?) {
        openMainWindow(section: .library)
    }

    @objc func showCurrent(_ sender: Any?) {
        openMainWindow(section: .current)
    }

    @objc func showPlaylists(_ sender: Any?) {
        openMainWindow(section: .playlists)
    }

    @objc func showSettings(_ sender: Any?) {
        openMainWindow(section: .settings)
    }

    @objc func replayOnboarding(_ sender: Any?) {
        appState?.replayOnboarding()
        openMainWindow()
    }

    @objc func rotateNextFromMenu(_ sender: Any?) {
        rotateNow()
    }

    @objc func previousWallpaperFromMenu(_ sender: Any?) {
        appState?.applyPreviousWallpaper()
    }

    @objc func randomWallpaperFromMenu(_ sender: Any?) {
        appState?.rotateRandom()
    }

    @objc func togglePauseFromMenu(_ sender: Any?) {
        togglePause()
    }

    @objc func toggleRotationFromMenu(_ sender: Any?) {
        toggleRotation()
    }

    @objc func toggleScheduleFromMenu(_ sender: Any?) {
        toggleSchedule()
    }

    @objc func openMainWindowFromMenu(_ sender: Any?) {
        openMainWindow()
    }

    func activateApp() {
        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    // MARK: - NSApplicationDelegate

    /// 处理聚焦搜索（Spotlight）选中壁纸的结果：打开主窗口并预览该壁纸。
    func application(_ application: NSApplication, continue userActivity: NSUserActivity, restorationHandler: @escaping ([any NSUserActivityRestoring]) -> Void) -> Bool {
        guard let id = SpotlightIndexer.wallpaperID(from: userActivity), let appState else { return false }
        guard appState.wallpaper(id: id) != nil else { return false }
        openMainWindow(section: .library)
        appState.requestedPreviewID = id
        return true
    }

    /// 处理 Finder 拖到 Dock 图标 / 右键「打开方式」传来的文件，以及 deskglow:// URL Scheme。
    func application(_ application: NSApplication, open urls: [URL]) {
        guard appState != nil else {
            pendingOpenURLs.append(contentsOf: urls)
            return
        }
        var fileURLs: [URL] = []
        for url in urls {
            if url.scheme?.lowercased() == "deskglow" {
                handleDeepLink(url)
            } else if url.isFileURL {
                fileURLs.append(url)
            }
        }
        if !fileURLs.isEmpty {
            appState?.importURLs(fileURLs)
            openMainWindow()
        }
    }

    /// deskglow:// 深链：next / pause / random / previous / apply?id=… / scene?name=… / open
    func handleDeepLink(_ url: URL) {
        guard let appState else { return }
        let host = (url.host ?? "").lowercased()
        let query = Self.deepLinkParameters(url)
        switch host {
        case "next":
            appState.rotateNow()
        case "random":
            appState.rotateRandom()
        case "previous":
            appState.applyPreviousWallpaper()
        case "pause":
            appState.togglePause()
        case "apply":
            if let idString = query["id"], let id = UUID(uuidString: idString), let item = appState.wallpaper(id: id) {
                appState.apply(item)
            } else if let name = query["name"], let item = appState.wallpapers.first(where: { $0.name.localizedCaseInsensitiveContains(name) }) {
                appState.apply(item)
            }
        case "scene":
            if let idString = query["id"], let id = UUID(uuidString: idString) {
                appState.applyScene(id)
            } else if let name = query["name"], let scene = appState.scenes.first(where: { $0.name == name }) {
                appState.applyScene(scene.id)
            }
        case "open":
            openMainWindow()
        default:
            openMainWindow()
        }
    }

    nonisolated static func deepLinkParameters(_ url: URL) -> [String: String] {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        var result = [String: String]()
        for item in items where result[item.name] == nil {
            guard let value = item.value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { continue }
            result[item.name] = value
        }
        return result
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // 桌面覆盖窗口即使在主窗口关闭后也始终可见，不能用 hasVisibleWindows 判断主窗口状态。
        openMainWindow()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // 关闭主窗口后继续在菜单栏 / 桌面运行，可通过菜单栏图标或 Dock 图标重新打开
        false
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        Self.ensureMainMenu()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if waitingForDesktop { return .terminateLater }
        guard let sync = appState?.prepareForTermination() else { return .terminateNow }
        // 不在主线程同步等待视频抽帧。异常媒体也不能阻止系统退出。
        waitingForDesktop = true
        Task { @MainActor [weak self] in
            await sync.value
            self?.finishTermination()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.finishTermination() }
        return .terminateLater
    }

    private func finishTermination() {
        guard waitingForDesktop else { return }
        waitingForDesktop = false
        NSApp.reply(toApplicationShouldTerminate: true)
    }

    func applicationWillTerminate(_ notification: Notification) {
        appState?.saveStateImmediately()
    }
}


// MARK: - 菜单状态联动

extension AppDelegate: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        guard let appState else { return true }
        switch menuItem.action {
        case #selector(toggleRotationFromMenu(_:)):
            menuItem.state = appState.rotationEnabled ? .on : .off
            menuItem.title = L10n.t(appState.rotationEnabled ? "自动轮换（已开启）" : "自动轮换（已关闭）")
        case #selector(toggleScheduleFromMenu(_:)):
            menuItem.state = appState.scheduleEnabled ? .on : .off
            menuItem.title = L10n.t(appState.scheduleEnabled ? "时间段切换（已开启）" : "时间段切换（已关闭）")
        case #selector(togglePauseFromMenu(_:)):
            menuItem.state = appState.isManuallyPaused ? .on : .off
            menuItem.title = L10n.t(appState.isManuallyPaused ? "恢复动态壁纸" : "暂停动态壁纸")
        case #selector(previousWallpaperFromMenu(_:)):
            return appState.previousWallpaperID != nil
        default:
            break
        }
        return true
    }
}
