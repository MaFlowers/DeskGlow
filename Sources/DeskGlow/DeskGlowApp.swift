import SwiftUI

/// 仅作为应用入口。菜单栏、Dock 菜单、主窗口与菜单栏图标均由 AppKit 侧（AppDelegate / MainMenuBuilder）管理。
/// 保留一个空的 Settings 场景以承载 SwiftUI App 生命周期（否则 `@main` 无法工作），
/// 并在启动后关闭 SwiftUI 自动创建的空「设置」窗口；真正的设置页在 AppKit 主窗口内。
@main
struct DeskGlowApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}
