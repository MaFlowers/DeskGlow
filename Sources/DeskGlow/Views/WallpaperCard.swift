import SwiftUI

// MARK: - 壁纸卡片

struct WallpaperCard: View {
    let wallpaper: Wallpaper
    var isSelecting: Bool = false
    var isSelected: Bool = false
    let onToggleSelect: () -> Void
    let onFocus: () -> Void
    let onPreview: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var appState: AppState
    @State private var isHovering = false
    @State private var showRename = false
    @State private var showTagEditor = false
    @State private var tagText = ""
    @State private var showAppRulePicker = false
    @State private var showDeleteConfirm = false
    @State private var renameText = ""

    private var isCurrentSelection: Bool {
        appState.selectedWallpaperID == wallpaper.id
    }

    private var isUsing: Bool {
        appState.isUsing(wallpaper.id)
    }

    private var highlighted: Bool {
        isSelecting ? isSelected : isCurrentSelection
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            thumbnail
            info
        }
        .background(highlighted ? DG.indigo.opacity(0.08) : Color(nsColor: .controlBackgroundColor))
        .clipShape(shape)
        .overlay(shape.strokeBorder(highlighted ? DG.indigo : Color.primary.opacity(isHovering ? 0.19 : 0.085),
                                    lineWidth: highlighted ? 2 : 0.7))
        .contentShape(shape)
        .shadow(color: Color.black.opacity(isHovering ? 0.115 : 0.035), radius: isHovering ? 9 : 3, x: 0, y: isHovering ? 4 : 1)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isHovering)
        .onHover { isHovering = $0 }
        .onTapGesture(count: 2) {
            onFocus()
            if isSelecting { onToggleSelect() } else { appState.apply(wallpaper) }
        }
        .onTapGesture {
            onFocus()
            if isSelecting { onToggleSelect() }
        }
        .modifier(WallpaperCardAccessibilityModifier(
            label: cardAccessibilityLabel,
            hint: isSelecting
                ? L10n.t("按空格或双击以选择或取消选择")
                : L10n.t("按空格预览，按回车设为壁纸；打开操作菜单可查看更多选项"),
            isSelected: highlighted,
            isFavorite: appState.isFavorite(wallpaper.id),
            onPrimary: { performPrimaryAccessibilityAction() },
            onPreview: { onPreview() },
            onApply: { appState.apply(wallpaper) },
            onFavorite: { toggleFavoriteWithAnnouncement() },
            onEditTags: {
                tagText = wallpaper.tags.joined(separator: "、")
                showTagEditor = true
            },
            onRename: {
                renameText = wallpaper.shortName
                showRename = true
            },
            onReveal: { appState.revealInFinder(wallpaper) }
        ))
        .onDrag {
            NSItemProvider(object: wallpaper.id.uuidString as NSString)
        }
        .contextMenu {
            contextMenuContent
        }
        .sheet(isPresented: $showTagEditor) {
            TagEditorSheet(wallpaper: wallpaper, initialText: tagText)
                .environmentObject(appState)
        }
        .sheet(isPresented: $showAppRulePicker) {
            AppRuleTargetPickerSheet(wallpaper: wallpaper)
                .environmentObject(appState)
        }
        .alert(L10n.t("从壁纸库移除？"), isPresented: $showDeleteConfirm) {
            Button(L10n.t("取消"), role: .cancel) {}
            Button(L10n.t("移除"), role: .destructive) {
                appState.removeFromLibrary(wallpaper)
            }
        } message: {
            if case .external = wallpaper.source {
                Text(L10n.t("只移除「%@」的订阅引用，原文件不会被删除。", wallpaper.shortName))
            } else {
                Text(L10n.t("将删除「%@」的图库副本。原文件不受影响，可在提示条中撤销。", wallpaper.shortName))
            }
        }
        .alert(L10n.t("重命名壁纸"), isPresented: $showRename) {
            TextField(L10n.t("名称"), text: $renameText)
            Button(L10n.t("取消"), role: .cancel) {}
            Button(L10n.t("保存")) {
                appState.renameWallpaper(wallpaper, to: renameText)
            }
        } message: {
            if case .external = wallpaper.source {
                Text(L10n.t("只修改显示名称，订阅文件名保持不变。"))
            } else {
                Text(L10n.t("重命名会同步修改壁纸库中的文件名。"))
            }
        }
    }

    private var cardAccessibilityLabel: String {
        var parts = ["\(wallpaper.shortName)，\(wallpaper.kindText)，\(wallpaper.resolutionText)"]
        if isUsing { parts.append(L10n.t("使用中")) }
        if appState.isFavorite(wallpaper.id) { parts.append(L10n.t("已收藏")) }
        if wallpaper.rating > 0 { parts.append(L10n.t("%@ 星", String(wallpaper.rating))) }
        if isSelecting { parts.append(isSelected ? L10n.t("已选中") : L10n.t("未选中")) }
        return parts.joined(separator: "，")
    }

    private func performPrimaryAccessibilityAction() {
        if isSelecting {
            onToggleSelect()
        } else {
            appState.apply(wallpaper)
        }
    }

    private func toggleFavoriteWithAnnouncement() {
        let willFavorite = !appState.isFavorite(wallpaper.id)
        appState.toggleFavorite(wallpaper)
        AccessibilitySupport.announce(willFavorite ? L10n.t("已收藏「%@」", wallpaper.shortName) : L10n.t("已取消收藏「%@」", wallpaper.shortName))
    }

    // MARK: 缩略图区域

    private var thumbnail: some View {
        let favorite = appState.isFavorite(wallpaper.id)
        return ThumbnailView(wallpaper: wallpaper, provider: appState.thumbnails)
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay(alignment: .topLeading) {
                if isSelecting {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, DG.indigo)
                        .font(.system(size: 22, weight: .medium))
                        .background(.black.opacity(0.38), in: Circle())
                        .padding(9)
                } else if isUsing {
                    PillBadge(text: L10n.t("使用中"), systemImage: "checkmark", background: .black.opacity(0.68))
                        .padding(9)
                }
            }
            .overlay(alignment: .topTrailing) {
                if !isSelecting {
                    HStack(spacing: 5) {
                        if isHovering {
                            imageButton("eye", title: L10n.t("查看大图"), action: onPreview)
                        }
                        imageButton(favorite ? "heart.fill" : "heart", title: favorite ? L10n.t("取消收藏") : L10n.t("收藏"),
                                    color: favorite ? Color(red: 1, green: 0.36, blue: 0.49) : .white,
                                    action: toggleFavoriteWithAnnouncement)
                    }
                    .padding(8)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if isHovering && !isSelecting {
                    Button { appState.apply(wallpaper) } label: {
                        Label(isUsing ? L10n.t("重新应用") : L10n.t("设为壁纸"), systemImage: "desktopcomputer")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .padding(.horizontal, 10)
                            .frame(height: 26)
                            .background(Color.black.opacity(0.69), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .padding(8)
                } else if wallpaper.kind == .video {
                    PillBadge(text: wallpaper.durationText ?? L10n.t("动态"), systemImage: "play.fill").padding(9)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if isHovering && !isSelecting {
                    imageButton("tag", title: L10n.t("编辑标签")) {
                        tagText = wallpaper.tags.joined(separator: "、")
                        showTagEditor = true
                    }
                    .padding(8)
                }
            }
            .overlay {
                if appState.brokenWallpaperIDs.contains(wallpaper.id) {
                    PillBadge(text: L10n.t("无法读取"), systemImage: "exclamationmark.triangle.fill")
                        .allowsHitTesting(false)
                }
            }
    }

    private func imageButton(_ symbol: String, title: String, color: Color = .white,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 26, height: 26)
                .background(.black.opacity(0.49), in: Circle())
                .overlay(Circle().strokeBorder(Color.white.opacity(0.2), lineWidth: 0.5))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(Text(title))
    }

    // MARK: 信息区域

    private var info: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Text(wallpaper.shortName)
                    .font(.system(size: 13.5, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
                if wallpaper.rating > 0 {
                    HStack(spacing: 2) {
                        Image(systemName: "star.fill").font(.system(size: 10)).foregroundStyle(.orange)
                        Text(String(wallpaper.rating)).font(.system(size: 11.5, weight: .medium))
                    }
                    .help(L10n.t("%@ 星", String(wallpaper.rating)))
                }
                if let family = wallpaper.dominantColorFamily {
                    let rgb = family.swatchRGB
                    Button {
                        appState.libraryFilter = .color(family)
                    } label: {
                        Circle().fill(Color(red: rgb.r, green: rgb.g, blue: rgb.b))
                            .frame(width: 11, height: 11)
                            .overlay(Circle().strokeBorder(Color.primary.opacity(0.20), lineWidth: 0.7))
                            .frame(width: 18, height: 19)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(isSelecting)
                    .accessibilityLabel(Text(L10n.t("主色调：%@", family.label)))
                    .help(wallpaper.dominantColorHex.map { L10n.t("按主色调筛选：%@（%@）", family.label, $0) } ?? family.label)
                }
            }
            .frame(height: 19)
            HStack(spacing: 5) {
                Text(wallpaper.resolutionText).layoutPriority(1)
                Text("·")
                if let tag = wallpaper.tags.first {
                    Text("#\(tag)").foregroundStyle(DG.indigo)
                } else if let folder = wallpaper.folderName {
                    Image(systemName: "folder").font(.system(size: 10))
                    Text(folder)
                } else {
                    Text(wallpaper.sizeText)
                }
            }
            .font(.system(size: 11.5))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .help(([wallpaper.resolutionText, wallpaper.sizeText] + wallpaper.tags).joined(separator: " · "))
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 11)
    }

    // MARK: 右键菜单

    @ViewBuilder
    private var contextMenuContent: some View {
        Button {
            onPreview()
        } label: {
            Label(L10n.t("查看大图"), systemImage: "eye")
        }

        Button {
            appState.apply(wallpaper)
        } label: {
            Label(L10n.t("设为桌面壁纸"), systemImage: "photo")
        }

        if appState.displays.count > 1 {
            Menu {
                Button {
                    appState.applyToAllDisplays(wallpaper)
                } label: {
                    Label(L10n.t("所有显示器"), systemImage: "display.2")
                }
                Divider()
                ForEach(appState.displays) { display in
                    Button {
                        appState.apply(wallpaper, toDisplay: display.id)
                    } label: {
                        Text(display.name)
                    }
                }
            } label: {
                Label(L10n.t("应用到显示器"), systemImage: "display")
            }
        }

        Divider()

        Button {
            appState.toggleFavorite(wallpaper)
        } label: {
            Label(
                appState.isFavorite(wallpaper.id) ? L10n.t("取消收藏") : L10n.t("收藏"),
                systemImage: appState.isFavorite(wallpaper.id) ? "heart.slash" : "heart"
            )
        }

        Button {
            tagText = wallpaper.tags.joined(separator: "、")
            showTagEditor = true
        } label: {
            Label(L10n.t("编辑标签…"), systemImage: "tag")
        }

        Menu {
            ForEach(0...5, id: \.self) { value in
                Button {
                    appState.setRating(value, for: wallpaper.id)
                } label: {
                    if value == 0 {
                        Label(L10n.t("清除评分"), systemImage: wallpaper.rating == 0 ? "checkmark" : "xmark.circle")
                    } else {
                        Label(String(repeating: "★", count: value), systemImage: wallpaper.rating == value ? "checkmark" : "star")
                    }
                }
            }
        } label: {
            Label(wallpaper.rating > 0 ? L10n.t("评分（%@ 星）", String(wallpaper.rating)) : L10n.t("评分"), systemImage: "star")
        }

        Button {
            showAppRulePicker = true
        } label: {
            Label(L10n.t("按应用切换时使用…"), systemImage: "app.badge")
        }

        Menu {
            ForEach(appState.playlists) { playlist in
                let contains = playlist.wallpaperIDs.contains(wallpaper.id)
                Button {
                    if contains {
                        appState.removeFromPlaylist(wallpaper.id, playlistID: playlist.id)
                    } else {
                        appState.addToPlaylist(wallpaper.id, playlistID: playlist.id)
                    }
                } label: {
                    Label(playlist.name, systemImage: contains ? "checkmark" : "plus")
                }
            }
            Divider()
            Button {
                let playlist = appState.createPlaylist(named: "")
                appState.addToPlaylist(wallpaper.id, playlistID: playlist.id)
                appState.scheduleToast(L10n.t("已创建「%@」并添加壁纸，可在播放列表中重命名", String(playlist.name)))
            } label: {
                Label(L10n.t("新建播放列表并添加"), systemImage: "plus.circle")
            }
        } label: {
            Label(L10n.t("添加到播放列表"), systemImage: "text.badge.plus")
        }

        Divider()

        Button {
            renameText = wallpaper.shortName
            showRename = true
        } label: {
            Label(L10n.t("重命名…"), systemImage: "pencil")
        }

        Button {
            appState.revealInFinder(wallpaper)
        } label: {
            Label(L10n.t("在访达中显示"), systemImage: "folder")
        }

        Divider()

        Button(role: .destructive) {
            showDeleteConfirm = true
        } label: {
            Label(L10n.t("从壁纸库移除"), systemImage: "trash")
        }
    }
}


private struct WallpaperCardAccessibilityModifier: ViewModifier {
    let label: String
    let hint: String
    let isSelected: Bool
    let isFavorite: Bool
    let onPrimary: () -> Void
    let onPreview: () -> Void
    let onApply: () -> Void
    let onFavorite: () -> Void
    let onEditTags: () -> Void
    let onRename: () -> Void
    let onReveal: () -> Void

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(label))
            .accessibilityHint(Text(hint))
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
            .accessibilityAction(.default, onPrimary)
            .accessibilityAction(named: Text(L10n.t("查看大图")), onPreview)
            .accessibilityAction(named: Text(L10n.t("设为桌面壁纸")), onApply)
            .accessibilityAction(named: Text(isFavorite ? L10n.t("取消收藏") : L10n.t("收藏")), onFavorite)
            .accessibilityAction(named: Text(L10n.t("编辑标签")), onEditTags)
            .accessibilityAction(named: Text(L10n.t("重命名")), onRename)
            .accessibilityAction(named: Text(L10n.t("在访达中显示")), onReveal)
    }
}
