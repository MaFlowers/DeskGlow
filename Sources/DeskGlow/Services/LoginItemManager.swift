import Foundation
import ServiceManagement

/// 开机自动启动（macOS 13+ SMAppService）。
enum LoginItemManager {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    /// 返回是否设置成功。未打包为 .app 或用户拒绝时会失败。
    @discardableResult
    static func setEnabled(_ enabled: Bool) -> Bool {
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                if SMAppService.mainApp.status == .enabled {
                    try SMAppService.mainApp.unregister()
                }
            }
            return true
        } catch {
            Log.integration.error("设置开机启动失败 enabled=\(enabled, privacy: .public) error=\(error.localizedDescription, privacy: .public)")
            return false
        }
    }
}
