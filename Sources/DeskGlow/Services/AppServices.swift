import Foundation

/// 进程内共享的 AppState 桥接：供 AppIntents 快捷指令在主进程中直接复用正在运行的全局状态。
/// 避免快捷指令再实例化一个 AppState 与主窗口、壁纸窗口管理器竞争桌面渲染与 state.json 写入。
@MainActor
enum AppServices {
    static weak var appState: AppState?
}
