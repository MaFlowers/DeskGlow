import Foundation
import os

/// 统一日志入口：按子系统分类，便于在「控制台」或 `log show` 中按类别过滤。
///
/// 用法：
/// ```swift
/// Log.library.error("导入失败：\(error.localizedDescription, privacy: .public)")
/// ```
enum Log {
    private static let subsystem = Bundle.main.bundleIdentifier ?? "com.deskglow.app"

    /// 壁纸库：导入、扫描、删除、撤销
    static let library = Logger(subsystem: subsystem, category: "library")
    /// 状态持久化与备份
    static let state = Logger(subsystem: subsystem, category: "state")
    /// 桌面窗口、壁纸渲染、加载失败
    static let render = Logger(subsystem: subsystem, category: "render")
    /// 系统桌面同步、封面帧、锁屏覆盖
    static let desktop = Logger(subsystem: subsystem, category: "desktop")
    /// 缩略图与图片缓存
    static let image = Logger(subsystem: subsystem, category: "image")
    /// 全局快捷键、开机启动、Spotlight 等系统集成
    static let integration = Logger(subsystem: subsystem, category: "integration")
    /// 定时器、轮换、时间段、定时任务
    static let schedule = Logger(subsystem: subsystem, category: "schedule")
}
