import AppKit
import IOKit.ps

/// 监控前台应用（是否全屏）与电池供电状态，用于自动暂停动态壁纸。
@MainActor
final class SystemMonitor {
    var onFullscreenChanged: ((Bool) -> Void)?
    var onBatteryChanged: ((Bool) -> Void)?

    private(set) var isFullscreenAppActive = false
    private(set) var isOnBattery = false

    private var workspaceObservers: [NSObjectProtocol] = []
    private var powerSource: CFRunLoopSource?
    private var screenObservers: [NSObjectProtocol] = []

    private let fullscreenBundleIDs: Set<String> = [
        "com.apple.ScreenSaver.Engine",
        "com.apple.loginwindow"
    ]

    func start() {
        isOnBattery = SystemMonitor.batteryPowerState() ?? false
        isFullscreenAppActive = computeFullscreen()

        let center = NSWorkspace.shared.notificationCenter
        let names: [Notification.Name] = [
            NSWorkspace.activeSpaceDidChangeNotification,
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification
        ]
        for name in names {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.refreshFullscreen()
                }
            }
            workspaceObservers.append(token)
        }

        let screenCenter = NotificationCenter.default
        for name in [NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification] {
            let token = screenCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.refreshFullscreen()
                }
            }
            screenObservers.append(token)
        }

        startPowerSourceMonitoring()
    }

    func stop() {
        pendingFullscreenCheck?.cancel()
        pendingFullscreenCheck = nil
        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers.forEach { center.removeObserver($0) }
        workspaceObservers.removeAll()

        let screenCenter = NotificationCenter.default
        screenObservers.forEach { screenCenter.removeObserver($0) }
        screenObservers.removeAll()

        if let powerSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), powerSource, .commonModes)
            self.powerSource = nil
        }
    }

    private var lastFullscreenCheck: Date = .distantPast
    private var pendingFullscreenCheck: DispatchWorkItem?

    /// 节流：短时间内多次触发（应用切换、窗口进出全屏）只计算一次，避免频繁遍历窗口列表。
    func refreshFullscreen() {
        pendingFullscreenCheck?.cancel()
        pendingFullscreenCheck = nil
        let now = Date()
        let interval: TimeInterval = 0.3
        if now.timeIntervalSince(lastFullscreenCheck) < interval {
            let work = DispatchWorkItem { [weak self] in
                Task { @MainActor in
                    self?.performFullscreenCheck()
                }
            }
            pendingFullscreenCheck = work
            DispatchQueue.main.asyncAfter(deadline: .now() + interval, execute: work)
            return
        }
        performFullscreenCheck()
    }

    private func performFullscreenCheck() {
        lastFullscreenCheck = Date()
        let value = computeFullscreen()
        guard value != isFullscreenAppActive else { return }
        isFullscreenAppActive = value
        onFullscreenChanged?(value)
    }

    // MARK: - 全屏检测

    static func coversScreen(window: CGRect, screen: CGRect) -> Bool {
        guard screen.width > 0, screen.height > 0 else { return false }
        let overlap = window.intersection(screen)
        return !overlap.isNull && overlap.width >= screen.width * 0.97 && overlap.height >= screen.height * 0.97
    }

    private func computeFullscreen() -> Bool {
        guard let app = NSWorkspace.shared.frontmostApplication else { return false }
        if fullscreenBundleIDs.contains(app.bundleIdentifier ?? "") {
            return true
        }

        // CGWindowBounds 与 AppKit 的 y 轴相反，统一使用 Quartz 全局坐标后再计算交集。
        let screenFrames = NSScreen.screens.compactMap { screen -> CGRect? in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
            return CGDisplayBounds(number.uint32Value)
        }
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let infoList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return false
        }

        let pid = app.processIdentifier
        for info in infoList {
            guard let ownerPID = info[kCGWindowOwnerPID as String] as? Int32, ownerPID == pid else { continue }
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0 else { continue }
            guard let boundsDict = info[kCGWindowBounds as String] as? [String: Any] else { continue }
            guard let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) else { continue }

            if screenFrames.contains(where: { Self.coversScreen(window: bounds, screen: $0) }) { return true }
        }
        return false
    }

    // MARK: - 电源监听

    private static weak var activeMonitor: SystemMonitor?

    private func startPowerSourceMonitoring() {
        SystemMonitor.activeMonitor = self
        let callback: IOPowerSourceCallbackType = { _ in
            Task { @MainActor in
                SystemMonitor.activeMonitor?.refreshPowerState()
            }
        }

        guard let source = IOPSNotificationCreateRunLoopSource(callback, nil)?.takeRetainedValue() else {
            return
        }
        powerSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    private func refreshPowerState() {
        guard let onBattery = SystemMonitor.batteryPowerState() else { return }
        guard onBattery != isOnBattery else { return }
        isOnBattery = onBattery
        onBatteryChanged?(onBattery)
    }

    /// 返回 true 表示当前由电池供电；台式机（无电池）返回 false。
    nonisolated static func batteryPowerState() -> Bool? {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return nil }
        guard let source = IOPSGetProvidingPowerSourceType(snapshot)?.takeUnretainedValue() else { return nil }
        return (source as String) == kIOPSBatteryPowerValue
    }
}
