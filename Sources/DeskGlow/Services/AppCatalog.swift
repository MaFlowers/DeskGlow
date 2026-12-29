import AppKit

/// 已安装应用目录：扫描 /Applications、/System/Applications 与用户 Applications，
/// 供「按应用自动切换」选择未运行的应用。
actor AppCatalog {
    static let shared = AppCatalog()
    struct Entry: Identifiable, Hashable, Sendable {
        let id: String       // bundleID
        let name: String
        let isRunning: Bool

        static func == (lhs: Entry, rhs: Entry) -> Bool { lhs.id == rhs.id }
        func hash(into hasher: inout Hasher) { hasher.combine(id) }
    }

    private var cachedApps: [Entry] = []
    private var cachedAt = Date.distantPast

    /// 枚举磁盘只在后台串行执行，运行中标记每次打开选择器时刷新。
    func installedApps() -> [Entry] {
        let ownBundleID = Bundle.main.bundleIdentifier
        if Date().timeIntervalSince(cachedAt) >= 600 {
            cachedApps = scanInstalledApps()
            cachedAt = Date()
        }
        var running: [String: Entry] = [:]
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guard let id = app.bundleIdentifier, !id.isEmpty, id != ownBundleID else { continue }
            running[id] = Entry(id: id, name: app.localizedName ?? id, isRunning: true)
        }
        var entries = cachedApps.map { running.removeValue(forKey: $0.id) ?? $0 }
        entries.append(contentsOf: running.values)
        return entries.sorted {
            if $0.isRunning != $1.isRunning { return $0.isRunning }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    private func scanInstalledApps() -> [Entry] {
        var seen = Set<String>()
        var result: [Entry] = []
        let ownBundleID = Bundle.main.bundleIdentifier

        let dirs = [
            URL(fileURLWithPath: "/Applications"),
            URL(fileURLWithPath: "/System/Applications"),
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
        ]
        let fm = FileManager.default
        for dir in dirs {
            guard let enumerator = fm.enumerator(
                at: dir,
                includingPropertiesForKeys: [.isApplicationKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { continue }
            for case let url as URL in enumerator {
                guard url.pathExtension.lowercased() == "app" else { continue }
                guard let bundle = Bundle(url: url),
                      let bundleID = bundle.bundleIdentifier,
                      !bundleID.isEmpty,
                      bundleID != ownBundleID,
                      seen.insert(bundleID).inserted else { continue }
                let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                    ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
                    ?? url.deletingPathExtension().lastPathComponent
                result.append(Entry(id: bundleID, name: name, isRunning: false))
            }
        }
        return result
    }
}
