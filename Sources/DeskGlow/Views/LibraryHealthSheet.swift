import SwiftUI

/// 壁纸库健康检查结果弹窗：展示异常项并支持一键修复。
struct LibraryHealthSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var report: LibraryHealth.Report?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.t("壁纸库健康检查"))
                    .font(.system(size: 16, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                if let report {
                    if report.isHealthy {
                        Text(L10n.t("已检查 %@ 张壁纸，全部正常。", String(report.totalChecked)))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    } else {
                        Text(L10n.t("已检查 %@ 张壁纸，发现 %@ 个需要处理的问题。", String(report.totalChecked), String(report.issues.count)))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text(L10n.t("正在检查壁纸库，请稍候…"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }

            Divider().opacity(0.5)

            if let report, !report.issues.isEmpty {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(report.issues, id: \.wallpaperID) { issue in
                            HStack(spacing: 10) {
                                Image(systemName: icon(for: issue.kind))
                                    .foregroundStyle(color(for: issue.kind))
                                    .frame(width: 18)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(issue.name)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .lineLimit(1)
                                    Text(issue.kind.label)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(sizeText(issue.fileSize))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                                Button(L10n.t("移除引用")) {
                                    remove(issue)
                                }
                                .controlSize(.small)
                            }
                            .padding(8)
                            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                    }
                }
                .frame(height: 260)
            } else if report == nil {
                VStack {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 60)
                }
            }

            Divider().opacity(0.5)

            HStack {
                if let report, !report.issues.isEmpty {
                    Text(L10n.t("「过大」项已降级显示可正常使用；「移除引用」只清理壁纸库记录，不删除磁盘上的原文件。"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Button(L10n.t("全部移除引用")) {
                    removeAll()
                }
                .disabled(report?.issues.isEmpty != false)
                Button(L10n.t("完成")) { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 560)
        .background(WindowBackground())
        .task {
            appState.runHealthCheck { result in
                self.report = result
            }
        }
    }

    private func remove(_ issue: LibraryHealth.Issue) {
        guard let item = appState.wallpaper(id: issue.wallpaperID) else { return }
        // 仅清理引用，不动磁盘原文件
        appState.removeReferenceOnly(item)
        report?.issues.removeAll { $0.wallpaperID == issue.wallpaperID }
    }

    private func removeAll() {
        guard let report else { return }
        let items = report.issues.compactMap { appState.wallpaper(id: $0.wallpaperID) }
        appState.removeFromLibrary(items, deleteFiles: false)
        self.report = LibraryHealth.Report(issues: [], totalChecked: report.totalChecked)
    }

    private func icon(for kind: LibraryHealth.IssueKind) -> String {
        switch kind {
        case .missing: return "questionmark.folder"
        case .emptyFile: return "doc"
        case .unreadable, .videoUnreadable: return "exclamationmark.triangle.fill"
        case .oversized: return "arrow.up.bin"
        }
    }

    private func color(for kind: LibraryHealth.IssueKind) -> Color {
        switch kind {
        case .missing, .emptyFile: return .orange
        case .unreadable, .videoUnreadable: return .red
        case .oversized: return .blue
        }
    }

    private func sizeText(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
