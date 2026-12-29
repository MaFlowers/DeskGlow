import Foundation
import Darwin

/// `state.json` 的读写、校验与备份。
///
/// 设计目标：任何一次写入都不应让用户丢失全部配置。
/// - 写入：每次使用独立临时文件并回读校验，校验通过才原子替换正式文件；失败时保留旧文件。
/// - 备份：覆盖有效状态前自动留一份快照（`state-<时间戳>.json`），自动备份最多保留 `maxBackups` 份、按间隔节流；
///   导入前的安全备份（`state-import-<时间戳>.json`）独立保留，不阻塞自动备份也不被自动轮换挤掉。
/// - 读取：正式文件损坏时先保留现场（`state.corrupt-*.json`），再按时间从新到旧尝试备份恢复，并在恢复成功后立即写回正式文件。
final class StateStore: @unchecked Sendable {
    /// 自动备份间隔：短时间内多次保存不重复生成备份。
    static let minBackupInterval: TimeInterval = 30 * 60
    /// 导入前安全备份的最大保留份数。
    static let maxImportBackups = 5

    enum LoadOutcome: Sendable {
        /// 没有状态文件（首次启动）
        case fresh
        /// 正常读取
        case loaded(PersistedState)
        /// 正式文件损坏，已从备份恢复并写回正式文件
        case recovered(PersistedState, backup: URL, quarantined: URL)
        /// 正式文件损坏且没有可用备份；原文件已另存为 `quarantined`
        case corrupt(quarantined: URL)
    }

    enum WriteError: Error, Sendable {
        case encodeFailed(String)
        case writeFailed(String)
        case verifyFailed
    }

    let stateURL: URL
    let backupDirectory: URL
    let maxBackups: Int

    private let fileManager = FileManager.default
    // 多个窗口或快捷指令可能各持有一个 store。读、备份和替换在进程内使用同一把锁。
    private static let lock = NSRecursiveLock()

    init(rootURL: URL, maxBackups: Int = 5) {
        stateURL = rootURL.appendingPathComponent("state.json")
        backupDirectory = rootURL.appendingPathComponent("StateBackups", isDirectory: true)
        self.maxBackups = max(1, maxBackups)
    }

    /// 每次写入独立临时文件名：避免多实例或跨进程并发保存时互相删除、覆盖同一个 `state.json.tmp`。
    private func makeTemporaryURL() -> URL {
        stateURL.deletingLastPathComponent()
            .appendingPathComponent(".state-write-\(ProcessInfo.processInfo.processIdentifier)-\(UUID().uuidString).json.tmp")
    }

    // MARK: - 日期与文件名解析（纯逻辑，供自检覆盖）

    /// 从备份文件名中解析 Unix 时间戳：兼容 `state-1700000000` 与 `state-import-1700000000`。
    private static func backupKey(_ url: URL) -> (time: Int, sequence: Int) {
        let stem = url.deletingPathExtension().lastPathComponent
        guard stem.hasPrefix("state-") else { return (0, 0) }
        let tail = stem.dropFirst(isImportBackup(url) ? "state-import-".count : "state-".count)
        let parts = tail.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count <= 2, let first = parts.first, let ts = Int(first), ts > 0 else { return (0, 0) }
        if parts.count == 1 { return (ts, 0) }
        guard let sequence = Int(parts[1]), sequence > 0, sequence < Int.max else { return (0, 0) }
        return (ts, sequence)
    }

    static func timestamp(of url: URL) -> Int { backupKey(url).time }

    /// 备份文件名中的时间戳（供自检使用）。
    static func timestampForTest(of url: URL) -> Int { timestamp(of: url) }

    static func isImportBackup(_ url: URL) -> Bool {
        url.deletingPathExtension().lastPathComponent.hasPrefix("state-import-")
    }

    static func makeBackupFileName(prefix: String, date: Date = Date()) -> String {
        "\(prefix)-\(Int(date.timeIntervalSince1970)).json"
    }

    /// 解码 `PersistedState`：同时兼容系统默认时间间隔日期与 ISO8601 日期字符串（含小数秒）。
    static func decodeState(from data: Data) -> PersistedState? {
        if let state = try? JSONDecoder().decode(PersistedState.self, from: data) {
            return state
        }
        let isoDecoder = JSONDecoder()
        isoDecoder.dateDecodingStrategy = .custom { decoder in
            let single = try decoder.singleValueContainer()
            if let str = try? single.decode(String.self) {
                let withFraction = ISO8601DateFormatter()
                withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                if let date = withFraction.date(from: str) { return date }
                let plain = ISO8601DateFormatter()
                plain.formatOptions = [.withInternetDateTime]
                if let date = plain.date(from: str) { return date }
            }
            if let number = try? single.decode(Double.self) {
                return Date(timeIntervalSinceReferenceDate: number)
            }
            throw DecodingError.dataCorruptedError(in: single, debugDescription: "无法解析日期字段")
        }
        return try? isoDecoder.decode(PersistedState.self, from: data)
    }

    // MARK: - 读取

    func load() -> LoadOutcome {
        Self.lock.lock()
        defer { Self.lock.unlock() }

        guard fileManager.fileExists(atPath: stateURL.path) else { return .fresh }
        if let state = Self.decodeState(fromURL: stateURL) {
            return .loaded(state)
        }

        // 正式文件损坏：先保留现场，避免后续保存把唯一线索覆盖掉
        let nowSec = Int(Date().timeIntervalSince1970)
        var quarantined = stateURL.deletingLastPathComponent()
            .appendingPathComponent("state.corrupt-\(nowSec).json")
        var suffix = 1
        while fileManager.fileExists(atPath: quarantined.path) {
            quarantined = stateURL.deletingLastPathComponent()
                .appendingPathComponent("state.corrupt-\(nowSec)-\(suffix).json")
            suffix += 1
        }
        do {
            try fileManager.copyItem(at: stateURL, to: quarantined)
        } catch {
            Log.state.error("保留损坏状态文件失败 error=\(error.localizedDescription, privacy: .public)")
        }
        Log.state.error("状态文件损坏，已另存为 \(quarantined.lastPathComponent, privacy: .public)")

        for backup in backups() {
            if let state = Self.decodeState(fromURL: backup) {
                // 立即把恢复出的健康状态原子写回正式文件：即使此刻崩溃或之后未做任何修改退出，磁盘上也已是有效配置。
                if let err = writeLocked(state) {
                    Log.state.error("恢复后写回正式状态文件失败 error=\(String(describing: err), privacy: .public)")
                }
                return .recovered(state, backup: backup, quarantined: quarantined)
            }
        }
        return .corrupt(quarantined: quarantined)
    }

    private static func decodeState(fromURL url: URL) -> PersistedState? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        if let state = decodeState(from: data) {
            return state
        }
        Log.state.error("状态文件解码失败 file=\(url.lastPathComponent, privacy: .public)")
        return nil
    }

    // MARK: - 写入

    /// 写入状态；返回 nil 表示成功。失败时正式文件保持不变。
    @discardableResult
    func write(_ state: PersistedState) -> WriteError? {
        Self.lock.lock()
        defer { Self.lock.unlock() }
        return writeLocked(state)
    }

    private func writeLocked(_ state: PersistedState) -> WriteError? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data: Data
        do {
            data = try encoder.encode(state)
        } catch {
            return .encodeFailed(String(describing: error))
        }

        let tempURL = makeTemporaryURL()
        do {
            try fileManager.createDirectory(
                at: stateURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(to: tempURL, options: .withoutOverwriting)
        } catch {
            try? fileManager.removeItem(at: tempURL)
            return .writeFailed(String(describing: error))
        }

        guard let verify = try? Data(contentsOf: tempURL),
              verify == data, Self.decodeState(from: verify) != nil else {
            try? fileManager.removeItem(at: tempURL)
            Log.state.error("状态写入后回读校验未通过，已保留原文件")
            return .verifyFailed
        }

        rotateBackupIfNeededLocked()

        // 临时文件和目标位于同一目录。rename 原子覆盖，也适用于多实例同时首次保存。
        guard Darwin.rename(tempURL.path, stateURL.path) == 0 else {
            let reason = String(cString: strerror(errno))
            try? fileManager.removeItem(at: tempURL)
            return .writeFailed(reason)
        }
        return nil
    }

    // MARK: - 备份

    /// 现有全部可用备份（自动备份 + 导入前安全备份，按时间从新到旧）。
    func backups() -> [URL] {
        guard let items = try? fileManager.contentsOfDirectory(
            at: backupDirectory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return [] }
        return items
            .filter {
                $0.lastPathComponent.hasPrefix("state-") &&
                $0.pathExtension == "json" &&
                Self.timestamp(of: $0) > 0
            }
            .sorted { Self.backupKey($0) > Self.backupKey($1) }
    }

    private func automaticBackups() -> [URL] {
        backups().filter { !Self.isImportBackup($0) }
    }

    private func importBackups() -> [URL] {
        backups().filter { Self.isImportBackup($0) }
    }

    private func rotateBackupIfNeededLocked() {
        guard fileManager.fileExists(atPath: stateURL.path) else { return }
        let autoExisting = automaticBackups()
        let now = Int(Date().timeIntervalSince1970)
        if let newest = autoExisting.first {
            let last = Self.timestamp(of: newest)
            if last <= now && now - last < Int(Self.minBackupInterval) { return }
        }

        // 在节流判断之后再解码旧状态，避免每次保存都重复解码整个壁纸库。
        guard Self.decodeState(fromURL: stateURL) != nil else { return }
        let destination = backupDirectory.appendingPathComponent("state-\(now).json")
        do {
            try fileManager.createDirectory(at: backupDirectory, withIntermediateDirectories: true)
            try fileManager.copyItem(at: stateURL, to: destination)
        } catch {
            Log.state.error("创建状态备份失败 error=\(error.localizedDescription, privacy: .public)")
            return
        }

        // 超出上限时只淘汰最旧的自动备份，不影响导入前安全备份
        let after = automaticBackups()
        for url in after.dropFirst(maxBackups) {
            try? fileManager.removeItem(at: url)
        }
    }

    /// 写入一份显式备份（例如导入配置前的安全备份），返回生成的备份 URL。
    @discardableResult
    func writeBackup(_ state: PersistedState, prefix: String = "state-import", date: Date = Date()) -> URL? {
        Self.lock.lock()
        defer { Self.lock.unlock() }
        do {
            try fileManager.createDirectory(at: backupDirectory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(state)
            let base = Self.makeBackupFileName(prefix: prefix, date: date)
            var url = backupDirectory.appendingPathComponent(base)
            // 同一秒连续恢复也要保留各次操作前的状态，包括自动轮换删除了最早一份的情况。
            if prefix == "state-import" {
                let stem = String(base.dropLast(5))
                let latest = importBackups().first { Self.timestamp(of: $0) == Int(date.timeIntervalSince1970) }
                if let latest {
                    let next = Self.backupKey(latest).sequence + 1
                    url = backupDirectory.appendingPathComponent("\(stem)-\(next).json")
                }
            }
            try data.write(to: url, options: .withoutOverwriting)
            if prefix == "state-import" {
                for old in importBackups().dropFirst(Self.maxImportBackups) {
                    try? fileManager.removeItem(at: old)
                }
            }
            return url
        } catch {
            Log.state.error("写入显式备份失败 error=\(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// 用指定备份覆盖正式状态文件；成功返回 true。
    @discardableResult
    func restore(from backup: URL) -> Bool {
        Self.lock.lock()
        defer { Self.lock.unlock() }
        guard let state = Self.decodeState(fromURL: backup) else { return false }
        return writeLocked(state) == nil
    }

    /// 清空状态文件与全部备份（仅在用户主动「清空所有数据」时调用）。
    func clearAll() {
        Self.lock.lock()
        defer { Self.lock.unlock() }
        try? fileManager.removeItem(at: stateURL)
        try? fileManager.removeItem(at: backupDirectory)
        if let entries = try? fileManager.contentsOfDirectory(atPath: stateURL.deletingLastPathComponent().path) {
            for name in entries where name.hasPrefix(".state-write-") && name.hasSuffix(".json.tmp") {
                try? fileManager.removeItem(at: stateURL.deletingLastPathComponent().appendingPathComponent(name))
            }
        }
    }
}
