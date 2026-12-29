import AppKit
import SwiftUI

/// 承载 SwiftUI 主界面的 AppKit 窗口。
/// 使用独立的 NSWindow 而不是 SwiftUI WindowGroup，便于从菜单栏面板 / Dock 图标可靠地重新打开。
@MainActor
final class MainWindowController: NSObject, NSWindowDelegate {
    private let appState: AppState
    private let window: NSWindow

    init(appState: AppState) {
        self.appState = appState
        let hosting = NSHostingController(rootView: ContentView().environmentObject(appState))
        let window = NSWindow(contentViewController: hosting)
        window.title = "DeskGlow"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.setContentSize(NSSize(width: 1180, height: 760))
        window.contentMinSize = NSSize(width: 980, height: 640)
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.toolbarStyle = .unifiedCompact
        if !window.setFrameAutosaveName("main-AppWindow-1") {
            window.center()
        }
        self.window = window
        super.init()
        window.delegate = self
    }

    func show() {
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        window.makeKeyAndOrderFront(nil)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        // 关闭主窗口只是隐藏，应用继续在菜单栏 / 桌面运行
        sender.orderOut(nil)
        return false
    }
}
