import AppKit

/// 让集成测试可以验证完整的接管、切换及恢复流程，不写入测试机器的桌面。
@MainActor
struct DesktopImageClient {
    typealias Options = [NSWorkspace.DesktopImageOptionKey: Any]
    var displays: () -> [DisplayInfo]
    var current: (String) -> URL?
    var options: (String) -> Options
    var set: (URL, String, Options) throws -> Void

    static var system: Self {
        func screen(_ id: String) -> NSScreen? {
            NSScreen.screens.first { DisplayInfo.screenID(for: $0) == id }
        }
        return Self(displays: DisplayInfo.current, current: { id in
            screen(id).flatMap { NSWorkspace.shared.desktopImageURL(for: $0) }
        }, options: { id in
            screen(id).flatMap { NSWorkspace.shared.desktopImageOptions(for: $0) } ?? [:]
        }, set: { url, id, options in
            guard let display = screen(id) else { throw CocoaError(.fileNoSuchFile) }
            try NSWorkspace.shared.setDesktopImageURL(url, for: display, options: options)
        })
    }
}

@MainActor
final class SystemDesktopManager {
    private let rootURL: URL
    private let stillURL: URL
    private let snapshotURL: URL
    private let client: DesktopImageClient
    private var lastKey: String?
    private var lastScreenKeys: [String: String] = [:]
    private var lastCompositeCleanup: Date?
    private var lastRestoreIDs: Set<String>?
    private var applyToken = 0
    private(set) var pendingSync: Task<Void, Never>?
    private(set) var hasLockOverride = false
    var stillFrameOffset: Double = 1.0
    var onFailure: (() -> Void)?
    private var notifiedFailure = false

    init(rootURL: URL, client: DesktopImageClient? = nil) {
        self.rootURL = rootURL
        self.client = client ?? .system
        stillURL = rootURL.appendingPathComponent("DesktopStill", isDirectory: true)
        snapshotURL = rootURL.appendingPathComponent("originalDesktop.json")
    }

    func sync(plan: WallpaperWindowManager.Plan) {
        guard !hasLockOverride else { return }
        let displays = client.displays()
        guard !displays.isEmpty else { return }
        let request = DesktopStillRenderer.Request(plan: plan, displays: displays, offset: stillFrameOffset, directory: stillURL)
        let key = request.renderKey
        guard lastKey != key else { return }
        let targets = request.targetIDs
        if targets.isEmpty {
            restoreOriginal()
            return
        }
        cancelPending()
        lastKey = key
        lastRestoreIDs = nil
        // 从镜像切到独立模式或清除某块屏幕时，只还原被释放的显示器。
        let released = Set(displays.map(\.id)).subtracting(targets)
        if !released.isEmpty { restore(screenIDs: released) }
        submit(request)
    }

    private func submit(_ request: DesktopStillRenderer.Request) {
        let token = applyToken
        pendingSync = Task(priority: .utility) { [weak self] in
            let outputs = await DesktopStillRenderer.shared.render(request)
            guard !Task.isCancelled, let self, self.applyToken == token else { return }
            self.pendingSync = nil
            let online = Set(self.client.displays().map(\.id))
            let targets = request.targetIDs.intersection(online)
            let available = outputs.filter { targets.contains($0.key) }
            let complete = self.commit(available, request: request)
            if !complete || available.count != targets.count {
                self.lastKey = nil
                self.reportFailure()
            } else {
                self.notifiedFailure = false
            }
        }
    }

    private func cancelPending() {
        applyToken += 1
        pendingSync?.cancel()
        pendingSync = nil
    }

    private func reportFailure() {
        guard !notifiedFailure else { return }
        notifiedFailure = true
        onFailure?()
    }

    /// 锁屏覆盖也走异步队列，解锁后绝不允许旧封面回写。
    func applyLockOverride(wallpaper: Wallpaper) {
        guard let snapshot = loadSnapshot(), !snapshot.screens.isEmpty else { return }
        let managed = Set(snapshot.screens.map(\.id))
        let displays = client.displays().filter { managed.contains($0.id) }
        guard !displays.isEmpty else { return }
        cancelPending()
        hasLockOverride = true
        lastKey = nil
        var plan = WallpaperWindowManager.Plan()
        for screen in displays { plan.perScreen[screen.id] = wallpaper }
        submit(.init(plan: plan, displays: displays, offset: stillFrameOffset, directory: stillURL))
    }

    func clearLockOverride(plan: WallpaperWindowManager.Plan) {
        guard hasLockOverride else { return }
        cancelPending()
        hasLockOverride = false
        lastKey = nil
        sync(plan: plan)
    }

    // MARK: - 原系统桌面快照。兼容旧版缺少 lastAppliedPath 的文件。

    private struct DesktopSnapshot: Codable, Equatable {
        var screens: [ScreenSnapshot]
    }

    private struct ScreenSnapshot: Codable, Equatable {
        var id: String
        var imagePath: String
        var scaling: Int?
        var allowClipping: Bool?
        var fillColor: [Double]?
        var lastAppliedPath: String?

        var options: DesktopImageClient.Options {
            var result: DesktopImageClient.Options = [:]
            if let scaling { result[.imageScaling] = NSNumber(value: scaling) }
            if let allowClipping { result[.allowClipping] = NSNumber(value: allowClipping) }
            if let rgb = fillColor, rgb.count >= 3 {
                result[.fillColor] = NSColor(srgbRed: rgb[0], green: rgb[1], blue: rgb[2], alpha: 1)
            }
            return result
        }
    }

    private func loadSnapshot() -> DesktopSnapshot? {
        guard FileManager.default.fileExists(atPath: snapshotURL.path) else { return DesktopSnapshot(screens: []) }
        do { return try JSONDecoder().decode(DesktopSnapshot.self, from: Data(contentsOf: snapshotURL)) }
        catch {
            Log.desktop.error("原始桌面快照不可读，保留原文件并跳过接管")
            return nil
        }
    }

    @discardableResult
    private func saveSnapshot(_ snapshot: DesktopSnapshot) -> Bool {
        do {
            if snapshot.screens.isEmpty {
                if FileManager.default.fileExists(atPath: snapshotURL.path) { try FileManager.default.removeItem(at: snapshotURL) }
            } else {
                try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
                try JSONEncoder().encode(snapshot).write(to: snapshotURL, options: .atomic)
            }
            return true
        } catch {
            Log.desktop.error("保存原始桌面快照失败 error=\(error.localizedDescription, privacy: .private)")
            return false
        }
    }

    private func capture(_ id: String, original: URL) -> ScreenSnapshot {
        let options = client.options(id)
        var fill: [Double]?
        if let color = options[.fillColor] as? NSColor, let rgb = color.usingColorSpace(.sRGB) {
            fill = [Double(rgb.redComponent), Double(rgb.greenComponent), Double(rgb.blueComponent)]
        }
        return ScreenSnapshot(id: id, imagePath: original.path, scaling: (options[.imageScaling] as? NSNumber)?.intValue,
                              allowClipping: (options[.allowClipping] as? NSNumber)?.boolValue, fillColor: fill)
    }

    /// 成功持久化原桌面后才写系统设置。每次为新增的显示器单独补拍快照。
    private func commit(_ outputs: [String: URL], request: DesktopStillRenderer.Request) -> Bool {
        let fill = request.fillMode
        guard var snapshot = loadSnapshot() else { return false }
        let original = snapshot
        var skipped = Set<String>()
        var changes: [String: String] = [:]
        for (id, target) in outputs {
            let current = client.current(id)?.standardizedFileURL
            let targetPath = target.standardizedFileURL.path
            let revision = request.perScreen[id]?.kind == .image && request.collage.isEmpty && request.span == nil
                ? request.perScreen[id]?.renderKey ?? "" : ""
            let key = "\(targetPath)|\(fill.rawValue)|\(revision)"
            if current?.path == targetPath, lastScreenKeys[id] == key,
               snapshot.screens.contains(where: { $0.id == id && $0.lastAppliedPath == targetPath }) {
                continue
            }
            if let i = snapshot.screens.firstIndex(where: { $0.id == id }) {
                // 在 DeskGlow 之外更换过系统壁纸，保留用户最近一次选择。
                if let path = snapshot.screens[i].lastAppliedPath, let current, current.path != path,
                   !isManaged(current), current.path != snapshot.screens[i].imagePath {
                    snapshot.screens[i] = capture(id, original: current)
                }
            } else if let current, !isManaged(current) {
                snapshot.screens.append(capture(id, original: current))
            } else {
                skipped.insert(id)
                continue
            }
            if let i = snapshot.screens.firstIndex(where: { $0.id == id }) {
                snapshot.screens[i].lastAppliedPath = targetPath
                changes[id] = key
            }
        }
        guard snapshot == original || saveSnapshot(snapshot) else { return false }
        let options: DesktopImageClient.Options = [
            .imageScaling: (fill == .stretch ? NSImageScaling.scaleAxesIndependently : .scaleProportionallyUpOrDown).rawValue,
            .allowClipping: fill == .fill
        ]
        var failed = Set<String>()
        for (id, key) in changes {
            guard let url = outputs[id] else { continue }
            do {
                try client.set(url, id, options)
                lastScreenKeys[id] = key
            } catch {
                lastScreenKeys[id] = nil
                Log.desktop.error("同步系统桌面失败 error=\(error.localizedDescription, privacy: .private)")
                failed.insert(id)
            }
        }
        if !failed.isEmpty {
            snapshot.screens.removeAll { failed.contains($0.id) }
            snapshot.screens.append(contentsOf: original.screens.filter { failed.contains($0.id) })
            saveSnapshot(snapshot)
        }
        if request.span != nil || !request.collage.isEmpty || lastCompositeCleanup == nil {
            pruneComposites(keeping: snapshot)
        }
        return failed.isEmpty && skipped.isEmpty
    }

    private func isManaged(_ url: URL) -> Bool {
        url.standardizedFileURL.path.hasPrefix(rootURL.standardizedFileURL.path + "/")
    }

    func restoreOriginal() {
        let connected = Set(client.displays().map(\.id))
        guard connected != lastRestoreIDs || lastKey != nil || hasLockOverride || pendingSync != nil else { return }
        cancelPending()
        hasLockOverride = false
        lastKey = nil
        lastRestoreIDs = connected
        restore(screenIDs: connected)
    }

    private func restore(screenIDs: Set<String>) {
        for id in screenIDs { lastScreenKeys[id] = nil }
        guard let snapshot = loadSnapshot() else { lastRestoreIDs = nil; lastKey = nil; reportFailure(); return }
        guard !snapshot.screens.isEmpty else { return }
        var remaining: [ScreenSnapshot] = []
        var failed = false
        for item in snapshot.screens {
            guard screenIDs.contains(item.id) else { remaining.append(item); continue }
            if let previous = item.lastAppliedPath, let current = client.current(item.id)?.standardizedFileURL,
               current.path != previous, current.path != item.imagePath, !isManaged(current) {
                // 当前系统桌面由用户或第三方更新，不覆盖。
                continue
            }
            let original = URL(fileURLWithPath: item.imagePath)
            do {
                guard FileManager.default.fileExists(atPath: original.path) else { throw CocoaError(.fileNoSuchFile) }
                try client.set(original, item.id, item.options)
            } catch {
                failed = true
                remaining.append(item)
                Log.desktop.error("恢复系统桌面失败 error=\(error.localizedDescription, privacy: .private)")
            }
        }
        if remaining.count != snapshot.screens.count && !saveSnapshot(DesktopSnapshot(screens: remaining)) { failed = true }
        if failed { lastRestoreIDs = nil; lastKey = nil; reportFailure() }
    }

    // MARK: - 封面与合成图清理

    func clearCache() {
        cancelPending()
        lastKey = nil
        lastScreenKeys.removeAll()
        guard let snapshot = loadSnapshot() else { return }
        if snapshot.screens.isEmpty {
            try? FileManager.default.removeItem(at: stillURL)
        } else {
            // 离线屏幕和恢复失败的屏幕可能仍在使用静态帧。
            enqueueCleanup(keeping: snapshot, mode: .all)
        }
    }

    func removeStills(for ids: Set<UUID>) {
        guard !ids.isEmpty, let snapshot = loadSnapshot() else { return }
        enqueueCleanup(keeping: snapshot, mode: .changed(ids))
    }

    private func pruneComposites(keeping snapshot: DesktopSnapshot) {
        let now = Date()
        if let lastCompositeCleanup, now.timeIntervalSince(lastCompositeCleanup) < 60 { return }
        lastCompositeCleanup = now
        enqueueCleanup(keeping: snapshot, mode: .composites)
    }

    private func enqueueCleanup(keeping snapshot: DesktopSnapshot, mode: DesktopStillRenderer.Cleanup) {
        let protected = Set(snapshot.screens.compactMap(\.lastAppliedPath))
        let directory = stillURL
        let now = Date()
        Task(priority: .utility) {
            await DesktopStillRenderer.shared.cleanup(in: directory, keeping: protected, mode: mode, requestedAt: now)
        }
    }
}
