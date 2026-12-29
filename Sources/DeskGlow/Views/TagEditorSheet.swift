import SwiftUI
import AppKit

/// 编辑壁纸标签：逗号 / 顿号分隔，自动去重。
struct TagEditorSheet: View {
    let wallpaper: Wallpaper
    let initialText: String
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var text: String = ""

    private var previewTags: [String] {
        WallpaperRules.parseTags(text)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.t("编辑标签"))
                    .font(.system(size: 16, weight: .semibold))
                Text(L10n.t("为「%@」添加标签，例如「夜景、动漫、工作」。用逗号或顿号分隔。", String(wallpaper.shortName)))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            TextField(L10n.t("标签"), text: $text)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 13))

            if !previewTags.isEmpty {
                HStack(spacing: 6) {
                    ForEach(previewTags, id: \.self) { tag in
                        Text(tag)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.accentColor.opacity(0.12), in: Capsule())
                    }
                }
            }

            if !appState.allTags.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text(L10n.t("已有标签（点击添加）"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(appState.allTags, id: \.self) { tag in
                                Button {
                                    appendTag(tag)
                                } label: {
                                    Text(tag)
                                        .font(.system(size: 11))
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
                Button(L10n.t("取消")) {
                    dismiss()
                }
                Button(L10n.t("保存")) {
                    appState.setTags(previewTags, for: wallpaper.id)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
        .background(WindowBackground())
        .onAppear {
            text = initialText
        }
    }

    private func appendTag(_ tag: String) {
        var current = WallpaperRules.parseTags(text)
        if !current.contains(where: { $0.lowercased() == tag.lowercased() }) {
            current.append(tag)
        }
        text = current.joined(separator: "、")
    }
}

/// 从壁纸卡片右键「按应用切换时使用…」：选择应用并直接创建规则。
struct AppRuleTargetPickerSheet: View {
    let wallpaper: Wallpaper
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var apps: [AppCatalog.Entry] = []
    @State private var searchText = ""
    @State private var selectedApp: AppCatalog.Entry?
    @State private var targetDisplayID: String?
    @State private var onlyWhenFullscreen = false

    private var filteredApps: [AppCatalog.Entry] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return apps }
        return apps.filter { $0.name.lowercased().contains(query) || $0.id.lowercased().contains(query) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.t("按应用切换时使用"))
                    .font(.system(size: 16, weight: .semibold))
                Text(L10n.t("选择应用：当它在前台时，桌面临时显示「%@」。", String(wallpaper.shortName)))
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

            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(filteredApps) { app in
                        appRow(app)
                    }
                }
                .padding(4)
            }
            .frame(height: 300)
            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            HStack(spacing: 12) {
                if appState.displays.count > 1 {
                    Menu {
                        Button {
                            targetDisplayID = nil
                        } label: {
                            Label(L10n.t("所有显示器"), systemImage: targetDisplayID == nil ? "checkmark" : "display")
                        }
                        Divider()
                        ForEach(appState.displays) { display in
                            Button {
                                targetDisplayID = display.id
                            } label: {
                                Label(
                                    display.name + (display.isMain ? L10n.t("（主显示器）") : ""),
                                    systemImage: targetDisplayID == display.id ? "checkmark" : "display"
                                )
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "display")
                                .font(.system(size: 11))
                            Text(targetDisplayName)
                                .font(.system(size: 12))
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 8, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                }
                Toggle(L10n.t("仅全屏时生效"), isOn: $onlyWhenFullscreen)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12))
                Spacer()
                Button(L10n.t("取消")) {
                    dismiss()
                }
                Button(L10n.t("添加规则")) {
                    guard let selectedApp else { return }
                    appState.addAppRule(
                        bundleID: selectedApp.id,
                        appName: selectedApp.name,
                        wallpaperID: wallpaper.id,
                        targetDisplayID: targetDisplayID,
                        onlyWhenFullscreen: onlyWhenFullscreen
                    )
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(selectedApp == nil)
            }
        }
        .padding(20)
        .frame(width: 520)
        .background(WindowBackground())
        .task {
            let list = await AppCatalog.shared.installedApps()
            if !Task.isCancelled { apps = list }
        }
    }

    private var targetDisplayName: String {
        guard let targetDisplayID, let display = appState.displays.first(where: { $0.id == targetDisplayID }) else {
            return L10n.t("所有显示器")
        }
        return display.name
    }

    private func appRow(_ app: AppCatalog.Entry) -> some View {
        let isSelected = selectedApp?.id == app.id
        return Button {
            selectedApp = app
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
                        .help(L10n.t("正在运行"))
                }
                Spacer(minLength: 0)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                }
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
