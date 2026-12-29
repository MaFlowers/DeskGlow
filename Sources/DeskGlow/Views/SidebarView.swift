import SwiftUI
import AppKit

struct SidebarView: View {
    @EnvironmentObject private var appState: AppState

    @AppStorage("library.showFolders") private var showFolders = true
    @AppStorage("library.showTags") private var showTags = true
    @AppStorage("library.showColors") private var showColors = true

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            brandHeader

            VStack(alignment: .leading, spacing: 2) {
                filterRow(.all, title: L10n.t("sidebar.all"), symbol: "square.grid.2x2", count: appState.wallpapers.count)
                filterRow(.favorites, title: L10n.t("sidebar.favorites"), symbol: "heart", count: appState.favorites.count)
                filterRow(.recent, title: L10n.t("sidebar.recent"), symbol: "clock.arrow.circlepath", count: appState.recentWallpaperIDs.count)
                sectionRow(.current, symbol: "display", count: nil)
                sectionRow(.playlists, symbol: "rectangle.stack", count: appState.playlists.count)
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 11)

            Divider().padding(.horizontal, 16).opacity(0.5)
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 2) {
                    SectionLabel(title: L10n.t("分类"))
                    filterRow(.images, title: L10n.t("sidebar.images"), symbol: "photo", count: appState.imageCount)
                    filterRow(.videos, title: L10n.t("sidebar.videos"), symbol: "play.rectangle", count: appState.videoCount)
                    filterRow(.unused, title: L10n.t("sidebar.unused"), symbol: "tray", count: appState.unusedWallpaperCount)

                    if !appState.catalog.colorCounts.isEmpty {
                        disclosure(L10n.t("色系"), expanded: $showColors)
                        if showColors { colorPalette }
                    }
                    if !appState.folders.isEmpty {
                        disclosure(L10n.t("文件夹"), expanded: $showFolders)
                        if showFolders {
                            ForEach(appState.folders, id: \.self) { folder in
                                filterRow(.folder(folder), title: folder, symbol: "folder", count: appState.catalog.folderCounts[folder, default: 0])
                            }
                            if let looseCount = appState.catalog.folderCounts[""], looseCount > 0 {
                                filterRow(.folder(""), title: L10n.t("未分类"), symbol: "folder.badge.questionmark", count: looseCount)
                            }
                        }
                    }
                    if !appState.allTags.isEmpty {
                        disclosure(L10n.t("标签"), expanded: $showTags)
                        if showTags {
                            ForEach(appState.allTags, id: \.self) { tag in
                                filterRow(.tag(tag), title: tag, symbol: "tag", count: appState.catalog.tagCounts[tag.lowercased(), default: 0])
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 16)
            }

            Divider().opacity(0.55)
            if let current = appState.featuredWallpaper { nowPlaying(current) }
            sectionRow(.settings, symbol: "gearshape", count: nil)
                .padding(.horizontal, 10)
                .padding(.vertical, 9)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(
            ZStack {
                VisualEffectView(material: .sidebar, blendingMode: .withinWindow)
                LinearGradient(colors: [DG.indigo.opacity(0.055), Color.clear], startPoint: .topLeading, endPoint: .bottom)
            }.ignoresSafeArea()
        )
    }

    private var brandHeader: some View {
        HStack(spacing: 10) {
            AppLogoView(size: 34)
            Text("DeskGlow")
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .tracking(-0.4)
            Spacer()
            if appState.isScanningLibrary {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel(Text(L10n.t("正在更新壁纸库")))
                    .help(L10n.t("正在更新壁纸库"))
            }
        }
        .padding(.horizontal, 18)
        .frame(height: 74)
    }

    private func disclosure(_ title: String, expanded: Binding<Bool>) -> some View {
        Button {
            expanded.wrappedValue.toggle()
        } label: {
            HStack {
                Text(title)
                Spacer()
                Image(systemName: expanded.wrappedValue ? "chevron.down" : "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .frame(width: 12)
            }
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.top, 14)
            .padding(.bottom, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(Text(expanded.wrappedValue ? L10n.t("已展开") : L10n.t("已折叠")))
    }

    private var colorPalette: some View {
        let families = ColorFamily.allCases.filter { appState.catalog.colorCounts[$0] != nil }
        // 七个色块正好排满侧栏。更多颜色用两行，避免最后一个单独占一行。
        let columns = families.count == 7 ? 7 : 6
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 1.5), count: columns), spacing: 4) {
            ForEach(families) { family in
                let selected = isFilterSelected(.color(family))
                let count = appState.catalog.colorCounts[family, default: 0]
                Button {
                    appState.libraryFilter = selected ? .all : .color(family)
                    appState.sidebarSection = .library
                } label: {
                    Circle()
                        .fill(swatchColor(for: family))
                        .frame(width: 17, height: 17)
                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.16), lineWidth: 0.75))
                        .frame(width: 25, height: 25)
                        .overlay(Circle().strokeBorder(selected ? DG.indigo : Color.clear, lineWidth: 2))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(family.label))
                .accessibilityValue(Text(String(count)))
                .accessibilityAddTraits(selected ? [.isSelected] : [])
                .help("\(family.label) · \(count)")
            }
        }
        .padding(.horizontal, 6)
    }

    private func nowPlaying(_ item: Wallpaper) -> some View {
        let paused = item.kind == .video && appState.shouldPausePlayback
        return HStack(spacing: 6) {
            Button {
                appState.sidebarSection = .current
            } label: {
                HStack(spacing: 9) {
                    ThumbnailView(wallpaper: item, provider: appState.thumbnails)
                        .frame(width: 49, height: 37)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(DG.hairline))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.shortName)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        HStack(spacing: 4) {
                            Circle().fill(paused ? Color.orange : Color.green).frame(width: 6, height: 6)
                            Text(paused ? L10n.t("已暂停") : L10n.t("使用中"))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            if appState.rotationEnabled {
                                Image(systemName: "arrow.triangle.2.circlepath")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                                    .help(L10n.t("自动轮换已开启"))
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(item.shortName)
            if appState.wallpapers.count > 1 {
                Button { appState.rotateNow() } label: {
                    Image(systemName: "forward.end.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .frame(width: 26, height: 26)
                        .background(Color.primary.opacity(0.055), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(L10n.t("action.next")))
                .help(L10n.t("action.next"))
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 13)
        .padding(.bottom, 2)
    }

    // MARK: - 行

    private func isFilterSelected(_ filter: LibraryFilter) -> Bool {
        appState.sidebarSection == .library && appState.libraryFilter == filter
    }

    private func filterRow(_ filter: LibraryFilter, title: String, symbol: String, count: Int) -> some View {
        SidebarRow(
            title: title,
            symbol: symbol,
            count: count,
            isSelected: isFilterSelected(filter)
        ) {
            appState.libraryFilter = filter
            appState.sidebarSection = .library
        }
    }

    private func swatchColor(for family: ColorFamily) -> Color {
        let rgb = family.swatchRGB
        return Color(red: rgb.r, green: rgb.g, blue: rgb.b)
    }

    private func sectionRow(_ section: SidebarSection, symbol: String, count: Int?) -> some View {
        SidebarRow(
            title: section.title,
            symbol: symbol,
            count: count,
            isSelected: appState.sidebarSection == section
        ) {
            appState.sidebarSection = section
        }
    }
}

private struct SidebarRow: View {
    let title: String
    let symbol: String
    let count: Int?
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: isSelected ? .semibold : .medium))
                    .frame(width: 20)
                    .foregroundStyle(isSelected ? DG.indigo : Color.secondary)
                Text(title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                    .foregroundStyle(isSelected ? DG.indigo : Color.primary)
                Spacer(minLength: 6)
                if let count, count > 0 {
                    Text("\(count)")
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(isSelected ? DG.indigo.opacity(0.9) : Color.secondary)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 33)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(backgroundColor)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
        .help(title)
        .accessibilityValue(Text(count.map { String($0) } ?? ""))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovering = hovering
            }
        }
    }

    private var backgroundColor: Color {
        if isSelected {
            return DG.indigo.opacity(0.13)
        }
        if isHovering {
            return Color.primary.opacity(0.055)
        }
        return .clear
    }
}
