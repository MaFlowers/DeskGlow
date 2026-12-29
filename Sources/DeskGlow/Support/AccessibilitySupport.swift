import AppKit
import SwiftUI

/// 无障碍辅助：VoiceOver 播报、第一响应者焦点分类、SwiftUI 窗口捕获。
enum AccessibilitySupport {

    /// 向辅助技术播报简短状态变化（例如收藏成功、壁纸已切换、播放列表顺序已调整）。
    @MainActor
    static func announce(_ message: String) {
        guard NSWorkspace.shared.isVoiceOverEnabled || AXIsProcessTrusted() else {
            return
        }
        let target: Any = NSApp.mainWindow.map { $0 as Any } ?? (NSApp as Any)
        NSAccessibility.post(
            element: target,
            notification: .announcementRequested,
            userInfo: [.announcement: message]
        )
    }

    /// 把 AppKit 当前第一响应者映射为键盘策略可理解的类别。
    @MainActor
    static func classifyResponder(_ responder: NSResponder?) -> KeyboardNavigationPolicy.ResponderKind {
        guard let responder else { return .canvas }

        // NSTextView / 正在编辑文本的 field editor（NSText）
        if let textView = responder as? NSTextView {
            return textView.isEditable ? .textInput : .canvas
        }
        if let text = responder as? NSText, text.isEditable {
            return .textInput
        }

        // 消费方向键或空格的特殊控件
        if responder is NSSegmentedControl
            || responder is NSPopUpButton
            || responder is NSSlider
            || responder is NSComboBox
            || responder is NSStepper
            || responder is NSTableView
            || responder is NSOutlineView
            || responder is NSCollectionView {
            return .arrowConsumingControl
        }

        if responder is NSButton {
            return .buttonLike
        }

        return .canvas
    }

    /// 是否存在当前打开的 Sheet、模态窗口或浮层弹窗（包含子卡片自行弹出的重命名/标签弹窗）。
    @MainActor
    static func hasOpenSheetOrModal(in window: NSWindow?) -> Bool {
        if NSApp.modalWindow != nil { return true }
        if let window, window.sheets.isEmpty == false { return true }
        for candidate in NSApp.windows where candidate.isVisible {
            if candidate.sheetParent != nil { return true }
        }
        return false
    }
}

/// 获取承载当前 SwiftUI 视图的真实 `NSWindow`，用于键盘事件窗口归属判断和网格宽度测量。
struct WindowAccessor: NSViewRepresentable {
    var onResolve: (NSWindow?) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async { [weak view] in
            onResolve(view?.window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        let window = nsView.window
        DispatchQueue.main.async {
            onResolve(window)
        }
    }
}
