import Foundation

/// 壁纸库健康检查：找出无法显示、引用丢失、超出大小限制或有风险的壁纸。
enum LibraryHealth {
    enum IssueKind: String, Codable, Hashable, Sendable, CaseIterable {
        /// 文件不存在或已被移动
        case missing
        /// 文件为空（0 字节）
        case emptyFile
        /// 图片解码失败（文件损坏或格式不支持）
        case unreadable
        /// 图片超过解码大小阈值（`ImageLoader.maxFileBytes`）
        case oversized
        /// 视频文件无法读取轨道信息
        case videoUnreadable

        var label: String {
            switch self {
            case .missing: return L10n.t("文件不存在")
            case .emptyFile: return L10n.t("文件为空")
            case .unreadable: return L10n.t("图片已损坏或格式不支持")
            case .oversized: return L10n.t("文件过大，仅降级显示")
            case .videoUnreadable: return L10n.t("视频无法解码")
            }
        }

        /// 是否可以通过「从壁纸库移除」安全修复
        var removable: Bool { true }
    }

    struct Issue: Hashable, Sendable {
        let wallpaperID: UUID
        let name: String
        let kind: IssueKind
        var fileSize: Int64
    }

    struct Report: Sendable {
        var issues: [Issue]
        var totalChecked: Int

        var isHealthy: Bool { issues.isEmpty }

        func count(of kind: IssueKind) -> Int {
            issues.filter { $0.kind == kind }.count
        }

        var removableIDs: Set<UUID> {
            Set(issues.filter { $0.kind.removable }.map { $0.wallpaperID })
        }
    }

    /// 默认的图片解码大小阈值（与 `ImageLoader.maxFileBytes` 保持一致，由逻辑自检断言）。
    static let defaultMaxImageBytes: Int64 = 80 * 1024 * 1024

    /// 单条检查（供逻辑自检直接调用）。
    static func classify(
        kind: WallpaperKind,
        fileExists: Bool,
        fileSize: Int64,
        canDecode: Bool,
        maxImageBytes: Int64 = defaultMaxImageBytes
    ) -> IssueKind? {
        if !fileExists { return .missing }
        if fileSize == 0 { return .emptyFile }
        if !canDecode {
            return kind == .image ? .unreadable : .videoUnreadable
        }
        if kind == .image, fileSize > maxImageBytes { return .oversized }
        return nil
    }

    /// 在后台执行完整检查。`fileProvider` 便于测试注入，默认读取真实磁盘。
    static func inspect(
        wallpapers: [Wallpaper],
        fileExists: @Sendable (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) },
        fileSize: @Sendable (URL) -> Int64 = { url in
            Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        },
        maxImageBytes: Int64 = defaultMaxImageBytes,
        decodeProbe: @Sendable (Wallpaper) async -> Bool
    ) async -> Report {
        var issues: [Issue] = []
        for item in wallpapers {
            let exists = fileExists(item.url)
            let size = exists ? fileSize(item.url) : 0
            var canDecode = true
            if exists && size > 0 {
                // 超过阈值的图片仅做头信息/缩略图探测，decodeProbe 内部决定开销
                canDecode = await decodeProbe(item)
            } else {
                canDecode = false
            }
            if let issue = classify(kind: item.kind, fileExists: exists, fileSize: size, canDecode: canDecode, maxImageBytes: maxImageBytes) {
                issues.append(Issue(wallpaperID: item.id, name: item.shortName, kind: issue, fileSize: size))
            }
        }
        // 按严重度排序：缺失 > 空文件 > 损坏 > 过大
        func rank(_ kind: IssueKind) -> Int {
            switch kind {
            case .missing: return 0
            case .emptyFile: return 1
            case .unreadable, .videoUnreadable: return 2
            case .oversized: return 3
            }
        }
        issues.sort { rank($0.kind) < rank($1.kind) }
        return Report(issues: issues, totalChecked: wallpapers.count)
    }
}
