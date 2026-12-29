import SwiftUI

struct InlineSearchField: View {
    @Binding var text: String
    let prompt: String
    var focusOnAppear = false
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .focused($focused)
                .accessibilityLabel(Text(prompt))
                .onExitCommand {
                    if !text.isEmpty { text.removeAll() } else { focused = false }
                }
            if !text.isEmpty {
                Button { text.removeAll(); focused = true } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(L10n.t("清除搜索"))
                .accessibilityLabel(Text(L10n.t("清除搜索")))
            }
        }
        .font(.system(size: 12.5))
        .padding(.horizontal, 10)
        .frame(height: 33)
        .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
            .strokeBorder(focused ? DG.indigo.opacity(0.7) : Color.primary.opacity(0.055), lineWidth: focused ? 1.5 : 0.5))
        .onAppear { if focusOnAppear { focused = true } }
    }
}

struct CompactActionButton: View {
    let symbol: String
    let title: String
    var color: Color = .primary
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(color)
                .frame(width: 33, height: 33)
                .background(Color.primary.opacity(hovered && isEnabled ? 0.105 : 0.055),
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(Text(title))
        .opacity(isEnabled ? 1 : 0.42)
        .onHover { hovered = $0 }
    }
}

/// 避免为每一行预建上千个菜单项。打开选择器时才查询，列表仅加载可见的缩略图。
struct WallpaperPickerMenu: View {
    let title: String
    let selectedID: UUID?
    var allowClear: Bool = true
    var clearTitle: String? = nil
    var emptyTitle: String? = nil
    var omittedIDs: Set<UUID> = []
    var width: CGFloat? = 175
    var showsThumbnail = true
    let onSelect: (UUID?) -> Void
    @EnvironmentObject private var appState: AppState
    @State private var opened = false
    @State private var search = ""

    var body: some View {
        Button {
            search = ""
            opened = true
        } label: {
            HStack(spacing: 8) {
                if let selected = appState.wallpaper(id: selectedID) {
                    if showsThumbnail {
                        ThumbnailView(wallpaper: selected, provider: appState.thumbnails)
                            .frame(width: 38, height: 24)
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    }
                    Text(selected.shortName).lineLimit(1).truncationMode(.middle)
                } else {
                    Image(systemName: "photo").foregroundStyle(.secondary)
                    Text(emptyTitle ?? L10n.t("选择壁纸")).lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
            }
            .font(.system(size: 12.5))
            .padding(.horizontal, 9)
            .frame(width: width, height: 34)
            .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(appState.wallpaper(id: selectedID)?.shortName ?? L10n.t("未设置")))
        .popover(isPresented: $opened, arrowEdge: .bottom) { picker }
    }

    private var picker: some View {
        let matches = appState.filteredWallpapers(filter: .all, query: search, sort: .favoritesFirst)
        let items = omittedIDs.isEmpty ? matches : matches.filter { !omittedIDs.contains($0.id) || $0.id == selectedID }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.headline).lineLimit(1)
                Spacer()
                if allowClear, selectedID != nil {
                    Button(clearTitle ?? L10n.t("清除选择")) { choose(nil) }.buttonStyle(.link).fixedSize()
                }
            }
            InlineSearchField(text: $search, prompt: L10n.t("搜索壁纸"), focusOnAppear: true)
                .onSubmit { if let item = items.first { choose(item.id) } }
            if items.isEmpty {
                Text(L10n.t("未找到匹配的壁纸")).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 3) {
                        ForEach(items) { item in
                            Button { choose(item.id) } label: {
                                HStack(spacing: 10) {
                                    ThumbnailView(wallpaper: item, provider: appState.thumbnails)
                                        .frame(width: 58, height: 36)
                                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.shortName).font(.system(size: 12, weight: .medium))
                                            .lineLimit(1).truncationMode(.middle)
                                        Text(item.resolutionText).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if item.id == selectedID {
                                        Image(systemName: "checkmark.circle.fill").foregroundStyle(DG.indigo)
                                    } else if appState.favorites.contains(item.id) {
                                        Image(systemName: "heart.fill").font(.caption).foregroundStyle(.pink)
                                    }
                                }
                                .padding(6).contentShape(Rectangle())
                                .background(DG.indigo.opacity(item.id == selectedID ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 8))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .id(search)
            }
        }
        .padding(14)
        .frame(width: 315, height: 374)
    }

    private func choose(_ id: UUID?) {
        opened = false
        onSelect(id)
    }
}
