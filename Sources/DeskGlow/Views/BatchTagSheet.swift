import SwiftUI
import AppKit

/// 批量给所选壁纸加/删标签。
struct BatchTagSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    let selection: Set<UUID>
    let onApply: ([String], Bool) -> Void

    @State private var text = ""

    private var tags: [String] {
        WallpaperRules.parseTags(text)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.t("批量编辑标签"))
                    .font(.system(size: 16, weight: .semibold))
                Text(L10n.t("给所选的 %@ 张壁纸统一添加标签（逗号或顿号分隔）。", String(selection.count)))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            TextField(L10n.t("要添加的标签，例如「夜景、动漫」"), text: $text)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 13))

            if !appState.allTags.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text(L10n.t("或从已有标签中移除"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(appState.allTags, id: \.self) { tag in
                                Button {
                                    onApply([tag], false)
                                    dismiss()
                                } label: {
                                    HStack(spacing: 4) {
                                        Text(tag)
                                            .font(.system(size: 11))
                                        Image(systemName: "minus.circle")
                                            .font(.system(size: 9))
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.primary.opacity(0.06), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }

            HStack {
                Spacer()
                Button(L10n.t("取消")) { dismiss() }
                Button(L10n.t("添加")) {
                    onApply(tags, true)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(tags.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 420)
        .background(WindowBackground())
    }
}

/// 查找疑似重复的壁纸（同分辨率且文件大小接近）。
struct DuplicateFinderSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    private struct Row: Identifiable {
        let id: UUID
        let group: [UUID]
        let isFirst: Bool
    }
    @State private var rows: [Row]?
    @State private var preview: Wallpaper?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.t("查找重复壁纸")).font(.system(size: 16, weight: .semibold))
                Text(L10n.t("同类型、同分辨率且大小相差不超过 2% 的文件会分在一组。请预览确认内容。"))
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            if let rows {
                if rows.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "checkmark.circle").font(.system(size: 28)).foregroundStyle(DG.indigo)
                        Text(L10n.t("没有发现疑似重复的壁纸")).font(.system(size: 12.5)).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 5) {
                            ForEach(rows) { row in
                                if let item = appState.wallpaper(id: row.id) {
                                    if row.isFirst {
                                        Text(L10n.t("%@ 等 %@ 张", item.shortName, String(row.group.count)))
                                            .font(.system(size: 12.5, weight: .semibold)).padding(.top, 9).lineLimit(1)
                                    }
                                    HStack(spacing: 10) {
                                        ThumbnailView(wallpaper: item, provider: appState.thumbnails)
                                            .frame(width: 64, height: 40)
                                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(item.shortName).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                                            Text("\(item.resolutionText) · \(item.sizeText)")
                                                .font(.system(size: 11)).foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        CompactActionButton(symbol: "eye", title: L10n.t("查看大图")) { preview = item }
                                        CompactActionButton(symbol: "folder", title: L10n.t("在访达中显示")) { appState.revealInFinder(item) }
                                    }
                                    .padding(8)
                                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                                }
                            }
                        }
                    }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            HStack {
                Spacer()
                Button(L10n.t("关闭")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 560, height: 468)
        .background(WindowBackground())
        .task(id: ObjectIdentifier(appState.catalog)) {
            let items = appState.wallpapers
            let output = await Task.detached(priority: .userInitiated) {
                let map = WallpaperRules.suspectedDuplicates(in: items)
                var result: [Row] = []
                for item in items {
                    guard let ids = map[item.id] else { continue }
                    let members = [item.id] + ids
                    for id in members { result.append(Row(id: id, group: members, isFirst: id == item.id)) }
                }
                return result
            }.value
            if !Task.isCancelled { rows = output }
        }
        .sheet(item: $preview) { item in
            WallpaperPreviewView(wallpaper: item, navigationIDs: rows?.first(where: { $0.id == item.id })?.group ?? [])
                .environmentObject(appState)
        }
    }
}

/// 使用统计：每张壁纸的应用次数与累计时长。
struct UsageStatsSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    private var rows: [(Wallpaper, WallpaperUsage)] {
        appState.wallpapers
            .compactMap { item -> (Wallpaper, WallpaperUsage)? in
                guard let usage = appState.usageStats[item.id], usage.count > 0 || usage.totalSeconds > 0 else { return nil }
                return (item, usage)
            }
            .sorted { lhs, rhs in
                if lhs.1.count == rhs.1.count { return lhs.1.totalSeconds > rhs.1.totalSeconds }
                return lhs.1.count > rhs.1.count
            }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.t("壁纸使用统计"))
                    .font(.system(size: 16, weight: .semibold))
                Text(L10n.t("记录每张壁纸被应用为壁纸的次数与累计显示时长。"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            if rows.isEmpty {
                Text(L10n.t("还没有使用记录。应用壁纸后这里会出现统计。"))
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 60)
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(rows, id: \.0.id) { row in
                            HStack(spacing: 10) {
                                ThumbnailView(wallpaper: row.0, provider: appState.thumbnails)
                                    .frame(width: 44, height: 28)
                                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                Text(row.0.shortName)
                                    .font(.system(size: 12.5))
                                    .lineLimit(1)
                                Spacer()
                                Text(L10n.t("%@ 次", String(row.1.count)))
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                                    .frame(width: 48, alignment: .trailing)
                                Text(durationText(row.1.totalSeconds))
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                                    .frame(width: 74, alignment: .trailing)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                    }
                }
                .frame(height: 280)
            }

            HStack {
                Spacer()
                Button(L10n.t("关闭")) { dismiss() }
            }
        }
        .padding(20)
        .frame(width: 460)
        .background(WindowBackground())
    }

    private func durationText(_ seconds: Double) -> String {
        let total = Int(seconds)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        if hours > 0 { return L10n.t("%@ 小时 %@ 分", String(hours), String(minutes)) }
        if minutes > 0 { return L10n.t("%@ 分钟", String(minutes)) }
        return L10n.t("%@ 秒", String(total))
    }
}
