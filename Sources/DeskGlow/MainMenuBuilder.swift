import AppKit

/// 构建应用主菜单（替代 SwiftUI 的 `.commands`）。
/// 菜单项动作通过响应链发送到 AppDelegate，快捷键使用标准 ⌘ 组合。
@MainActor
enum MainMenuBuilder {
    /// 标识我们安装的「桌面」菜单项（与语言无关），用于判断主菜单是否已被 SwiftUI 覆盖。
    static let desktopMenuIdentifier = NSUserInterfaceItemIdentifier("com.deskglow.app.menu.desktop")

    static func install() {
        let mainMenu = NSMenu()

        // 应用菜单
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenuItem.submenu = appMenu
        appMenu.addItem(withTitle: L10n.t("menu.about"), action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: L10n.t("menu.settings"), action: #selector(AppDelegate.openSettings(_:)), keyEquivalent: ",")
        appMenu.addItem(.separator())
        let servicesItem = appMenu.addItem(withTitle: L10n.t("menu.services"), action: nil, keyEquivalent: "")
        let servicesMenu = NSMenu()
        servicesItem.submenu = servicesMenu
        NSApp.servicesMenu = servicesMenu
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: L10n.t("menu.hideApp"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: L10n.t("menu.hideOthers"), action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: L10n.t("menu.showAll"), action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: L10n.t("menu.quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        // 文件菜单
        let fileMenuItem = NSMenuItem()
        mainMenu.addItem(fileMenuItem)
        let fileMenu = NSMenu(title: L10n.t("menu.file"))
        fileMenuItem.submenu = fileMenu
        let importItem = fileMenu.addItem(withTitle: L10n.t("menu.import"), action: #selector(AppDelegate.importWallpaperFromMenu(_:)), keyEquivalent: "o")
        importItem.target = nil
        let pasteImportItem = fileMenu.addItem(withTitle: L10n.t("menu.importClipboard"), action: #selector(AppDelegate.importFromPasteboard(_:)), keyEquivalent: "v")
        pasteImportItem.keyEquivalentModifierMask = [.command, .shift]
        pasteImportItem.target = nil
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: L10n.t("menu.closeWindow"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")

        // 编辑菜单（支持文本输入框的复制粘贴）
        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: L10n.t("menu.edit"))
        editMenuItem.submenu = editMenu
        editMenu.addItem(withTitle: L10n.t("menu.undo"), action: Selector(("undo:")), keyEquivalent: "z")
        let redo = editMenu.addItem(withTitle: L10n.t("menu.redo"), action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: L10n.t("menu.cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: L10n.t("menu.copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: L10n.t("menu.paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: L10n.t("menu.selectAll"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        // 显示菜单
        let viewMenuItem = NSMenuItem()
        mainMenu.addItem(viewMenuItem)
        let viewMenu = NSMenu(title: L10n.t("menu.view"))
        viewMenuItem.submenu = viewMenu
        viewMenu.addItem(withTitle: L10n.t("sidebar.library"), action: #selector(AppDelegate.showLibrary(_:)), keyEquivalent: "1")
        viewMenu.addItem(withTitle: L10n.t("sidebar.current"), action: #selector(AppDelegate.showCurrent(_:)), keyEquivalent: "2")
        viewMenu.addItem(withTitle: L10n.t("sidebar.playlists"), action: #selector(AppDelegate.showPlaylists(_:)), keyEquivalent: "3")
        viewMenu.addItem(withTitle: L10n.t("sidebar.settings"), action: #selector(AppDelegate.showSettings(_:)), keyEquivalent: "4")
        viewMenu.addItem(.separator())
        viewMenu.addItem(withTitle: L10n.t("menu.replayOnboarding"), action: #selector(AppDelegate.replayOnboarding(_:)), keyEquivalent: "")
        viewMenu.addItem(.separator())
        viewMenu.addItem(withTitle: L10n.t("menu.enterFullScreen"), action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        let fullScreen = viewMenu.items.last
        fullScreen?.keyEquivalentModifierMask = [.command, .control]

        // 桌面菜单
        let desktopMenuItem = NSMenuItem()
        desktopMenuItem.identifier = desktopMenuIdentifier
        mainMenu.addItem(desktopMenuItem)
        let desktopMenu = NSMenu(title: L10n.t("menu.desktop"))
        desktopMenuItem.submenu = desktopMenu
        let nextItem = desktopMenu.addItem(withTitle: L10n.t("menu.next"), action: #selector(AppDelegate.rotateNextFromMenu(_:)), keyEquivalent: "n")
        nextItem.keyEquivalentModifierMask = [.command, .option]
        let previousItem = desktopMenu.addItem(withTitle: L10n.t("menu.previous"), action: #selector(AppDelegate.previousWallpaperFromMenu(_:)), keyEquivalent: "p")
        previousItem.keyEquivalentModifierMask = [.command, .option]
        let pauseItem = desktopMenu.addItem(withTitle: L10n.t("menu.pause"), action: #selector(AppDelegate.togglePauseFromMenu(_:)), keyEquivalent: "b")
        pauseItem.keyEquivalentModifierMask = [.command, .option]
        let randomItem = desktopMenu.addItem(withTitle: L10n.t("menu.random"), action: #selector(AppDelegate.randomWallpaperFromMenu(_:)), keyEquivalent: "r")
        randomItem.keyEquivalentModifierMask = [.command, .option]
        desktopMenu.addItem(.separator())
        desktopMenu.addItem(withTitle: L10n.t("menu.autoRotation"), action: #selector(AppDelegate.toggleRotationFromMenu(_:)), keyEquivalent: "")
        desktopMenu.addItem(withTitle: L10n.t("menu.schedule"), action: #selector(AppDelegate.toggleScheduleFromMenu(_:)), keyEquivalent: "")

        // 窗口菜单
        let windowMenuItem = NSMenuItem()
        mainMenu.addItem(windowMenuItem)
        let windowMenu = NSMenu(title: L10n.t("menu.window"))
        windowMenuItem.submenu = windowMenu
        windowMenu.addItem(withTitle: L10n.t("menu.minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: L10n.t("menu.zoom"), action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: L10n.t("menu.openMainWindow"), action: #selector(AppDelegate.openMainWindowFromMenu(_:)), keyEquivalent: "")
        NSApp.windowsMenu = windowMenu

        // 帮助菜单
        let helpMenuItem = NSMenuItem()
        mainMenu.addItem(helpMenuItem)
        let helpMenu = NSMenu(title: L10n.t("menu.help"))
        helpMenuItem.submenu = helpMenu
        helpMenu.addItem(withTitle: L10n.t("menu.helpDoc"), action: #selector(AppDelegate.replayOnboarding(_:)), keyEquivalent: "")
        helpMenu.addItem(withTitle: L10n.t("menu.import"), action: #selector(AppDelegate.importWallpaperFromMenu(_:)), keyEquivalent: "")
        NSApp.helpMenu = helpMenu

        NSApp.mainMenu = mainMenu
    }
}
