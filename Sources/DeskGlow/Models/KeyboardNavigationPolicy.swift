import Foundation

/// 壁纸库键盘导航与焦点仲裁策略（纯逻辑，便于逻辑自检覆盖）。
///
/// 目标：
/// 1. 文本输入框（搜索、重命名、备注等）有焦点时，方向键/空格/回车完全交还给输入控件；
/// 2. 按钮、分段选择器、下拉框、滑杆等控件聚焦时，空格触发控件本身而非弹出预览；
/// 3. 有任何 Sheet / 弹窗 / Alert 打开，或事件不在主窗口内时，不拦截背景壁纸库的按键；
/// 4. 上下移动步长根据实际网格列数计算，而不是写死 3。
enum KeyboardNavigationPolicy {

    static let leftArrowKeyCode: UInt16 = 123
    static let rightArrowKeyCode: UInt16 = 124
    static let downArrowKeyCode: UInt16 = 125
    static let upArrowKeyCode: UInt16 = 126
    static let spaceKeyCode: UInt16 = 49
    static let returnKeyCode: UInt16 = 36
    static let keypadEnterKeyCode: UInt16 = 76
    static let escapeKeyCode: UInt16 = 53
    static let findFKeyCode: UInt16 = 3

    /// 当前键盘第一响应者的类别（由 AppKit 层映射后传入，保持本文件与 AppKit 解耦）。
    enum ResponderKind: Equatable, Sendable {
        /// 窗口本身、普通容器或卡片自身（方向键、空格、回车可自由用于壁纸导航）
        case canvas
        /// 文本输入框、可编辑文本视图或正在输入的 NSText 编辑器
        case textInput
        /// 普通按钮、复选框、开关：空格应触发控件本身；方向键可用于切换选中壁纸
        case buttonLike
        /// 会自行消费方向键的控件：分段选择器、下拉框、滑杆、列表/表格行、菜单
        case arrowConsumingControl
    }

    struct Context: Equatable, Sendable {
        var isLibrarySection: Bool = true
        var isMainWindowKey: Bool = true
        var hasOpenSheetOrModal: Bool = false
        var hasOpenMenu: Bool = false
        var hasModifiers: Bool = false
        var responder: ResponderKind = .canvas
        var itemCount: Int = 0
        var columnCount: Int = 1
        var selectedIndex: Int? = nil
        var hasSearchText: Bool = false
        var isSearchFocused: Bool = false

        init(
            isLibrarySection: Bool = true,
            isMainWindowKey: Bool = true,
            hasOpenSheetOrModal: Bool = false,
            hasOpenMenu: Bool = false,
            hasModifiers: Bool = false,
            responder: ResponderKind = .canvas,
            itemCount: Int = 0,
            columnCount: Int = 1,
            selectedIndex: Int? = nil,
            hasSearchText: Bool = false,
            isSearchFocused: Bool = false
        ) {
            self.isLibrarySection = isLibrarySection
            self.isMainWindowKey = isMainWindowKey
            self.hasOpenSheetOrModal = hasOpenSheetOrModal
            self.hasOpenMenu = hasOpenMenu
            self.hasModifiers = hasModifiers
            self.responder = responder
            self.itemCount = itemCount
            self.columnCount = columnCount
            self.selectedIndex = selectedIndex
            self.hasSearchText = hasSearchText
            self.isSearchFocused = isSearchFocused
        }
    }

    enum Action: Equatable, Sendable {
        /// 不拦截，交还系统或输入控件处理
        case passThrough
        /// 将选中项移动到指定下标
        case select(index: Int)
        /// 预览当前选中壁纸
        case previewSelection
        /// 将当前选中壁纸设为桌面壁纸
        case applySelection
        /// 聚焦搜索框
        case focusSearch
        /// 清空搜索并释放搜索框焦点
        case clearSearchAndUnfocus
    }

    /// 计算自适应网格在给定可用宽度下的列数（与 `GridItem(.adaptive(minimum: 228), spacing: 16)` 对齐）。
    static func columnCount(availableWidth: Double, minimumItemWidth: Double = 228, spacing: Double = 16) -> Int {
        guard minimumItemWidth > 0, spacing >= 0, availableWidth.isFinite else { return 1 }
        guard availableWidth >= minimumItemWidth else { return 1 }
        return max(1, Int((availableWidth + spacing) / (minimumItemWidth + spacing)))
    }

    /// 由当前选中下标和目标下标计算移动结果（夹取到合法区间，支持顺序下标越界保护）。
    static func clampedIndex(_ index: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return min(max(0, index), count - 1)
    }

    /// 给定方向键增量，计算下一个选中下标；无选中时统一回到第 0 张。
    static func nextIndex(current: Int?, offset: Int, count: Int) -> Int? {
        guard count > 0 else { return nil }
        guard let current, current >= 0, current < count else { return 0 }
        return min(max(0, current + offset), count - 1)
    }

    static func action(forKeyCode keyCode: UInt16, modifiers: KeyModifiers, context: Context) -> Action {
        // ⌘F 聚焦搜索：只要不在弹窗中、且在本应用的壁纸库窗口，即可使用（输入框内同样可用，用于快速全选/重搜）
        if keyCode == findFKeyCode && modifiers == .command {
            guard context.isLibrarySection, context.isMainWindowKey, !context.hasOpenSheetOrModal, !context.hasOpenMenu else {
                return .passThrough
            }
            return .focusSearch
        }

        guard context.isLibrarySection,
              context.isMainWindowKey,
              !context.hasOpenSheetOrModal,
              !context.hasOpenMenu,
              !context.hasModifiers else {
            return .passThrough
        }

        // 文本输入时 Esc 清空搜索并退出焦点（仅当搜索框有焦点时）
        if keyCode == escapeKeyCode {
            return (context.responder == .textInput && context.isSearchFocused) ? .clearSearchAndUnfocus : .passThrough
        }

        switch context.responder {
        case .textInput:
            return .passThrough
        case .arrowConsumingControl:
            if keyCode == spaceKeyCode { return .passThrough }
            switch keyCode {
            case leftArrowKeyCode, rightArrowKeyCode, upArrowKeyCode, downArrowKeyCode:
                return .passThrough
            default:
                return .passThrough
            }
        case .buttonLike:
            // 空格交给聚焦的按钮/开关自身处理，不能弹出大图预览
            if keyCode == spaceKeyCode { return .passThrough }
        case .canvas:
            break
        }

        guard context.itemCount > 0 else { return .passThrough }

        switch keyCode {
        case leftArrowKeyCode:
            return directionAction(current: context.selectedIndex, offset: -1, count: context.itemCount)
        case rightArrowKeyCode:
            return directionAction(current: context.selectedIndex, offset: 1, count: context.itemCount)
        case upArrowKeyCode:
            return directionAction(current: context.selectedIndex, offset: -max(1, context.columnCount), count: context.itemCount)
        case downArrowKeyCode:
            return directionAction(current: context.selectedIndex, offset: max(1, context.columnCount), count: context.itemCount)
        case spaceKeyCode:
            guard let index = context.selectedIndex, index >= 0 && index < context.itemCount else { return .passThrough }
            return .previewSelection
        case returnKeyCode, keypadEnterKeyCode:
            guard let index = context.selectedIndex, index >= 0 && index < context.itemCount else { return .passThrough }
            return .applySelection
        default:
            return .passThrough
        }
    }

    private static func directionAction(current: Int?, offset: Int, count: Int) -> Action {
        guard let next = nextIndex(current: current, offset: offset, count: count) else { return .passThrough }
        return .select(index: next)
    }

    struct KeyModifiers: OptionSet, Sendable {
        let rawValue: Int
        static let command = KeyModifiers(rawValue: 1 << 0)
        static let option = KeyModifiers(rawValue: 1 << 1)
        static let control = KeyModifiers(rawValue: 1 << 2)
        static let shift = KeyModifiers(rawValue: 1 << 3)

        var isEmpty: Bool { rawValue == 0 }
    }
}
