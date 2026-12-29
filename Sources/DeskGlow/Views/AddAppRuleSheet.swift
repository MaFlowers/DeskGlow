import SwiftUI
import AppKit

/// 添加「按应用切换」规则：选择应用 + 选择壁纸。
struct AddAppRuleSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var selectedApp: AppEntry?
    @State private var selectedWallpaperID: UUID?
    @State private var allApps: [AppEntry] = []
    @State private var loadingApps = true
    @State private var searchText = ""
    @State private var wallpaperSearch = ""
    @State private var targetDisplayID: String?
    @State private var onlyWhenFullscreen = false
    @State private var limitHours = false
    @State private var startHour = 9
    @State private var endHour = 18

    /// 应用条目：只保存 bundleID，图标在视图层按需缓存获取（避免 NSImage 参与哈希比较）。
    typealias AppEntry = AppCatalog.Entry

    private var filteredApps: [AppEntry] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return allApps }
        return allApps.filter { $0.name.lowercased().contains(query) || $0.id.lowercased().contains(query) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.t("按应用自动切换"))
                    .font(.system(size: 16, weight: .semibold))
                Text(L10n.t("选择一个应用和一张壁纸：该应用在前台时显示这张壁纸。"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            HStack(alignment: .top, spacing: 14) {
                // 应用列表
                VStack(alignment: .leading, spacing: 6) {
                    Text(L10n.t("应用"))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    InlineSearchField(text: $searchText, prompt: L10n.t("搜索应用"))
                        .frame(width: 230)
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            if loadingApps {
                                ProgressView().controlSize(.small).padding(.top, 16)
                            } else if filteredApps.isEmpty {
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
                    .frame(width: 230, height: 300)
                    .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                // 壁纸列表
                VStack(alignment: .leading, spacing: 6) {
                    Text(L10n.t("壁纸"))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    InlineSearchField(text: $wallpaperSearch, prompt: L10n.t("搜索壁纸"))
                        .frame(width: 300)
                    let matches = appState.filteredWallpapers(filter: .all, query: wallpaperSearch, sort: .favoritesFirst)
                    ScrollView {
                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 96, maximum: 140), spacing: 8, alignment: .top)],
                            alignment: .leading,
                            spacing: 8
                        ) {
                            ForEach(matches) { item in
                                wallpaperCell(item)
                            }
                        }
                        .padding(6)
                    }
                    .id(wallpaperSearch)
                    .frame(width: 300, height: 300)
                    .overlay {
                        if matches.isEmpty {
                            Text(L10n.t("未找到匹配的壁纸")).font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }

            HStack(spacing: 14) {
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
                Toggle(L10n.t("限定时段"), isOn: $limitHours)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12))
                if limitHours {
                    Picker(L10n.t("开始小时"), selection: $startHour) {
                        ForEach(0..<24, id: \.self) { h in
                            Text(String(format: "%02d:00", h)).tag(h)
                        }
                    }
                    .labelsHidden()
                    .accessibilityLabel(Text(L10n.t("开始小时")))
                    .frame(width: 74)
                    Text(L10n.t("至"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Picker(L10n.t("结束小时"), selection: $endHour) {
                        ForEach(0..<24, id: \.self) { h in
                            Text(String(format: "%02d:00", h)).tag(h)
                        }
                    }
                    .labelsHidden()
                    .accessibilityLabel(Text(L10n.t("结束小时")))
                    .frame(width: 74)
                }
                Spacer()
            }

            HStack {
                if let selectedApp, let id = selectedWallpaperID, let wallpaper = appState.wallpaper(id: id) {
                    Text(L10n.t("当「%@」%@时显示「%@」", String(selectedApp.name), L10n.t(onlyWhenFullscreen ? "全屏" : "在前台"), String(wallpaper.shortName)))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Text(L10n.t("请先选择一个应用和一张壁纸"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(L10n.t("取消")) {
                    dismiss()
                }
                Button(L10n.t("添加")) {
                    guard let selectedApp, let id = selectedWallpaperID else { return }
                    appState.addAppRule(
                        bundleID: selectedApp.id,
                        appName: selectedApp.name,
                        wallpaperID: id,
                        targetDisplayID: targetDisplayID,
                        onlyWhenFullscreen: onlyWhenFullscreen,
                        activeHourStart: limitHours ? startHour : nil,
                        activeHourEnd: limitHours ? endHour : nil
                    )
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(selectedApp == nil || appState.wallpaper(id: selectedWallpaperID) == nil)
            }
        }
        .padding(20)
        .frame(width: 620)
        .background(WindowBackground())
        .task {
            let list = await AppCatalog.shared.installedApps()
            guard !Task.isCancelled else { return }
            allApps = list
            loadingApps = false
        }
    }

    private var targetDisplayName: String {
        guard let targetDisplayID, let display = appState.displays.first(where: { $0.id == targetDisplayID }) else {
            return L10n.t("所有显示器")
        }
        return display.name
    }

    private func appRow(_ app: AppEntry) -> some View {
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
        .accessibilityLabel(Text(app.isRunning ? "\(app.name)，\(L10n.t("正在运行"))" : app.name))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
    }

    private func wallpaperCell(_ item: Wallpaper) -> some View {
        let isSelected = selectedWallpaperID == item.id
        return Button {
            selectedWallpaperID = item.id
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                ThumbnailView(wallpaper: item, provider: appState.thumbnails)
                    .frame(maxWidth: .infinity)
                    .frame(height: 60)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 2)
                    )
                Text(item.shortName)
                    .font(.system(size: 10.5))
                    .lineLimit(1)
            }
            .padding(4)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.12) : Color.clear)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(item.shortName))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
    }
}
