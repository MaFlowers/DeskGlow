import AppKit

/// 当前连接的显示器快照。
struct DisplayInfo: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let frame: CGRect
    let visibleFrame: CGRect
    let pixelWidth: Int
    let pixelHeight: Int
    let scale: CGFloat
    let isMain: Bool

    var resolutionText: String {
        "\(pixelWidth) × \(pixelHeight)"
    }

    var sizeText: String {
        "\(Int(frame.width)) × \(Int(frame.height))"
    }

    var bounds: CGRect { frame }

    static func current() -> [DisplayInfo] {
        // screens.first 对应菜单栏所在的主显示器。NSScreen.main 会随键盘焦点变化。
        return NSScreen.screens.enumerated().map { index, screen in
            let id = screenID(for: screen)
            let name = screen.localizedName
            let scale = screen.backingScaleFactor
            let pixelWidth = Int((screen.frame.width * scale).rounded())
            let pixelHeight = Int((screen.frame.height * scale).rounded())
            return DisplayInfo(
                id: id,
                name: name,
                frame: screen.frame,
                visibleFrame: screen.visibleFrame,
                pixelWidth: pixelWidth,
                pixelHeight: pixelHeight,
                scale: scale,
                isMain: index == 0
            )
        }
    }

    static func screenID(for screen: NSScreen) -> String {
        if let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
            return "display-\(number.uint32Value)"
        }
        return "display-\(screen.localizedName)"
    }
}

extension Notification.Name {
    static let screensDidChange = Notification.Name("DeskGlow.screensDidChange")
}

final class DisplayObserver {
    private var observer: NSObjectProtocol?

    init() {
        observer = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { _ in
            NotificationCenter.default.post(name: .screensDidChange, object: nil)
        }
    }

    deinit {
        if let observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }
}
