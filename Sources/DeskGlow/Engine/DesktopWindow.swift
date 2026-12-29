import AppKit

/// 铺在桌面图标层下方的无边框窗口。
/// 层级为 desktopIconWindow - 1：高于系统壁纸，低于桌面图标，不接收鼠标事件。
final class DesktopWindow: NSWindow {
    private var targetScreenID: String

    init(screen: NSScreen, contentView: NSView) {
        self.targetScreenID = DisplayInfo.screenID(for: screen)
        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        let level = Int(CGWindowLevelForKey(.desktopIconWindow)) - 1
        self.level = NSWindow.Level(rawValue: level)
        self.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        self.isOpaque = true
        self.backgroundColor = .black
        self.hasShadow = false
        self.ignoresMouseEvents = true
        self.isMovable = false
        self.isMovableByWindowBackground = false
        self.hidesOnDeactivate = false
        self.isReleasedWhenClosed = false
        self.animationBehavior = .none
        self.isExcludedFromWindowsMenu = true
        self.acceptsMouseMovedEvents = false

        self.contentView = contentView
        self.setFrame(screen.frame, display: true)
        self.orderFrontRegardless()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleScreenParametersChange),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    func attach(to screen: NSScreen) {
        targetScreenID = DisplayInfo.screenID(for: screen)
        if frame != screen.frame { setFrame(screen.frame, display: true) }
        if !isVisible { orderFrontRegardless() }
    }

    @objc private func handleScreenParametersChange() {
        if let screen = NSScreen.screens.first(where: { DisplayInfo.screenID(for: $0) == targetScreenID }) {
            setFrame(screen.frame, display: true)
        }
        orderFrontRegardless()
    }
}
