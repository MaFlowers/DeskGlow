import SwiftUI
import AppKit

/// 选择「忽略的应用」：这些应用在前台时不会触发按应用切换规则。
struct IgnoreAppsSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var apps: [AppCatalog.Entry] = []
    @State private var searchText = ""
    @State private var selection: Set<String> = []
    @State private var isLoading = true

    private var filteredApps: [AppCatalog.Entry] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return apps }
        return apps.filter { $0.name.lowercased().contains(query) || $0.id.lowercased().contains(query) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.t("忽略的应用"))
                    .font(.system(size: 16, weight: .semibold))
                Text(L10n.t("选中的应用在前台时不会触发任何「按应用自动切换」规则。"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                TextField(L10n.t("搜索应用"), text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

            if isLoading {
                ProgressView()
                    .controlSize(.regular)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .frame(height: 300)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        if filteredApps.isEmpty {
                            Text(L10n.t("没有匹配的应用"))
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .padding(.vertical, 16)
                        }
                        ForEach(filteredApps) { app in
                            appRow(app)
                        }
                    }
                    .padding(4)
                }
                .frame(height: 300)
                .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            HStack {
                Text(L10n.t("已选择 %@ 个", String(selection.count)))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Button(L10n.t("取消")) {
                    dismiss()
                }
                Button(L10n.t("保存")) {
                    appState.setIgnoredApps(Array(selection))
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 480)
        .background(WindowBackground())
        .task {
            selection = Set(appState.ignoredAppBundleIDs)
            isLoading = true
            let list = await AppCatalog.shared.installedApps()
            guard !Task.isCancelled else { return }
            apps = list
            isLoading = false
        }
    }

    private func appRow(_ app: AppCatalog.Entry) -> some View {
        let isSelected = selection.contains(app.id)
        return Button {
            if isSelected {
                selection.remove(app.id)
            } else {
                selection.insert(app.id)
            }
        } label: {
            HStack(spacing: 8) {
                Image(nsImage: AppIconProvider.icon(for: app.id))
                    .resizable()
                    .frame(width: 20, height: 20)
                Text(app.name)
                    .font(.system(size: 12.5))
                    .lineLimit(1)
                if app.isRunning {
                    Circle()
                        .fill(Color.green.opacity(0.8))
                        .frame(width: 6, height: 6)
                }
                Spacer(minLength: 0)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 13))
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary.opacity(0.5))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.14) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// 简单流式标签容器（用于展示忽略的应用）。
struct FlowChips: View {
    let items: [String]
    let names: [String: String]
    let onRemove: (String) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(items, id: \.self) { item in
                    let name = names[item] ?? item
                    HStack(spacing: 4) {
                        Text(name).help(item)
                            .font(.system(size: 11.5))
                        Button {
                            onRemove(item)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 8, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(L10n.t("移除忽略应用：%@", name)))
                        .help(L10n.t("移除 %@", name))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.primary.opacity(0.06), in: Capsule())
                }
            }
        }
    }
}
