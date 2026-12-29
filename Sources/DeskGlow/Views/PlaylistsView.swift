import SwiftUI
import UniformTypeIdentifiers
import AppKit

struct PlaylistsView: View {
    @EnvironmentObject private var appState: AppState
    @State private var selectedPlaylistID: UUID?
    @State private var showNewPlaylistAlert = false
    @State private var newPlaylistName = ""
    @State private var showRenameAlert = false
    @State private var renameText = ""
    @State private var showNoteAlert = false
    @State private var noteText = ""
    @State private var showAddPicker = false
    @State private var playlistToDelete: Playlist?

    private var selectedPlaylist: Playlist? {
        appState.playlists.first { $0.id == selectedPlaylistID } ?? appState.playlists.first
    }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: L10n.t("sidebar.playlists"), subtitle: L10n.t("playlists.subtitle")) {
                if !appState.playlists.isEmpty {
                    Button { newPlaylistName = ""; showNewPlaylistAlert = true } label: {
                        Label(L10n.t("新建播放列表"), systemImage: "plus")
                    }
                    .buttonStyle(PrimaryActionStyle())
                }
            }
            Divider().opacity(0.6)
            Group {
                if appState.playlists.isEmpty {
                    EmptyStateView(
                        symbol: "music.note.list",
                        title: L10n.t("还没有播放列表"),
                        message: L10n.t("播放列表可以把壁纸分组，例如「工作日上午」「夜间放松」。创建后可以指定某个列表作为自动轮换的范围，或在壁纸卡片的右键菜单里添加壁纸。"),
                        actionTitle: L10n.t("新建播放列表"),
                        action: { showNewPlaylistAlert = true }
                    )
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            playlistSelector
                            if let playlist = selectedPlaylist {
                                playlistDetail(playlist)
                            }
                        }
                        .padding(.horizontal, 24)
                        .padding(.top, 18)
                        .padding(.bottom, 36)
                    }
                }
            }
        }
        .background(WindowBackground())
        .onAppear {
            if selectedPlaylistID == nil {
                selectedPlaylistID = appState.playlists.first?.id
            }
        }
        .onChange(of: appState.playlists) { newValue in
            if !newValue.contains(where: { $0.id == selectedPlaylistID }) {
                selectedPlaylistID = newValue.first?.id
            }
        }
        .alert(L10n.t("新建播放列表"), isPresented: $showNewPlaylistAlert) {
            TextField(L10n.t("播放列表名称"), text: $newPlaylistName)
            Button(L10n.t("取消"), role: .cancel) {
                newPlaylistName = ""
            }
            Button(L10n.t("创建")) {
                let playlist = appState.createPlaylist(named: newPlaylistName)
                selectedPlaylistID = playlist.id
                newPlaylistName = ""
                appState.scheduleToast(L10n.t("已创建播放列表「%@」", String(playlist.name)))
            }
        } message: {
            Text(L10n.t("给播放列表起个名字，例如「工作日上午」。"))
        }
        .alert(L10n.t("重命名播放列表"), isPresented: $showRenameAlert) {
            TextField(L10n.t("名称"), text: $renameText)
            Button(L10n.t("取消"), role: .cancel) {}
            Button(L10n.t("保存")) {
                if let id = selectedPlaylistID {
                    appState.renamePlaylist(id, to: renameText)
                }
            }
        }
        .alert(L10n.t("播放列表备注"), isPresented: $showNoteAlert) {
            TextField(L10n.t("一句话描述这个列表的用途"), text: $noteText)
            Button(L10n.t("取消"), role: .cancel) {}
            Button(L10n.t("保存")) {
                if let id = selectedPlaylistID {
                    appState.setPlaylistNote(id, note: noteText)
                }
            }
        }
        .alert(L10n.t("删除播放列表？"), isPresented: Binding(
            get: { playlistToDelete != nil },
            set: { if !$0 { playlistToDelete = nil } }
        ), presenting: playlistToDelete) { playlist in
            Button(L10n.t("取消"), role: .cancel) {}
            Button(L10n.t("删除"), role: .destructive) { appState.deletePlaylist(playlist.id) }
        } message: { playlist in
            Text(L10n.t("将删除「%@」和相关的轮换设置，壁纸文件仍会保留。", playlist.name))
        }
        .sheet(isPresented: $showAddPicker) {
            AddWallpapersSheet(playlistID: selectedPlaylistID)
                .environmentObject(appState)
        }
    }

    // MARK: - 列表切换

    private var playlistSelector: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(appState.playlists) { playlist in
                        let selected = playlist.id == selectedPlaylistID
                        let cover = appState.wallpaper(id: playlist.wallpaperIDs.first)
                        Button { selectedPlaylistID = playlist.id } label: {
                            HStack(spacing: 10) {
                                Group {
                                    if let cover { ThumbnailView(wallpaper: cover, provider: appState.thumbnails) }
                                    else {
                                        Image(systemName: "photo.stack").foregroundStyle(.secondary)
                                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                                            .background(Color.primary.opacity(0.04))
                                    }
                                }
                                .frame(width: 54, height: 38)
                                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(playlist.name)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(selected ? DG.indigo : Color.primary)
                                        .lineLimit(1).truncationMode(.middle)
                                    HStack(spacing: 4) {
                                        Text(L10n.t("%@ 张壁纸", String(playlist.wallpaperIDs.count)))
                                        if appState.rotationPlaylistID == playlist.id {
                                            Image(systemName: "arrow.triangle.2.circlepath")
                                        }
                                    }
                                    .font(.system(size: 11.5)).foregroundStyle(.secondary)
                                }
                                .frame(width: 112, alignment: .leading)
                            }
                            .padding(9)
                            .background(selected ? DG.indigo.opacity(0.1) : Color.primary.opacity(0.045),
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(selected ? DG.indigo.opacity(0.65) : DG.hairline, lineWidth: selected ? 1.2 : 0.5))
                        }
                        .buttonStyle(.plain)
                        .id(playlist.id)
                        .help(playlist.name)
                        .accessibilityLabel(Text(playlist.name + " · " + L10n.t("%@ 张壁纸", String(playlist.wallpaperIDs.count))))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }
            .frame(height: 58)
            .onChange(of: selectedPlaylistID) { id in
                if let id { proxy.scrollTo(id) }
            }
        }
    }

    // MARK: - 列表详情

    private func playlistDetail(_ playlist: Playlist) -> some View {
        let items = playlist.wallpaperIDs.compactMap { appState.wallpaper(id: $0) }

        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(playlist.name)
                        .font(.system(size: 18, weight: .semibold)).lineLimit(1)
                        .truncationMode(.middle).help(playlist.name)
                        .accessibilityAddTraits(.isHeader)
                    if !playlist.note.isEmpty {
                        Text(playlist.note).font(.system(size: 12)).foregroundStyle(.secondary)
                            .lineLimit(2).help(playlist.note)
                    } else if !items.isEmpty {
                        Text(L10n.t("拖动壁纸可调整顺序")).font(.system(size: 11.5)).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                Button { showAddPicker = true } label: {
                    Label(L10n.t("添加壁纸"), systemImage: "plus")
                }
                .disabled(appState.wallpapers.isEmpty)
                .controlSize(.regular)
                let rotating = appState.rotationPlaylistID == playlist.id && appState.rotationEnabled
                Button {
                    if rotating {
                        appState.setRotationEnabled(false)
                        appState.setRotationPlaylist(nil)
                    } else {
                        appState.setRotationPlaylist(playlist.id)
                        appState.setRotationEnabled(true)
                        appState.scheduleToast(L10n.t("已启用「%@」自动轮换", playlist.name))
                    }
                } label: {
                    Label(rotating ? L10n.t("关闭自动轮换") : L10n.t("用作自动轮换"), systemImage: "arrow.triangle.2.circlepath")
                }
                .controlSize(.regular)
                .disabled(!rotating && items.count < 2)
                .help(items.count < 2 ? L10n.t("至少需要两张壁纸才能切换") : L10n.t("用作自动轮换"))
                Menu {
                    Button { renameText = playlist.name; showRenameAlert = true } label: {
                        Label(L10n.t("重命名"), systemImage: "pencil")
                    }
                    Button { noteText = playlist.note; showNoteAlert = true } label: {
                        Label(L10n.t("备注"), systemImage: "note.text")
                    }
                    Divider()
                    Button(role: .destructive) { playlistToDelete = playlist } label: {
                        Label(L10n.t("删除"), systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.system(size: 15)).frame(width: 26, height: 30)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel(Text(L10n.t("播放列表操作"))).help(L10n.t("播放列表操作"))
            }
            .padding(.top, 4)

            if items.isEmpty {
                PanelCard(title: L10n.t("列表还是空的")) {
                    Text(L10n.t("点击「添加壁纸」从壁纸库中挑选，或者在壁纸库卡片的右键菜单里选择「添加到播放列表」。"))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 214, maximum: 360), spacing: 16, alignment: .top)],
                    alignment: .leading,
                    spacing: 16
                ) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        PlaylistWallpaperCard(
                            wallpaper: item,
                            playlist: playlist,
                            index: index,
                            totalCount: items.count
                        )
                    }
                }
            }
        }
    }
}

private struct PlaylistWallpaperCard: View {
    let wallpaper: Wallpaper
    let playlist: Playlist
    var index: Int = 0
    var totalCount: Int = 1
    @EnvironmentObject private var appState: AppState
    @State private var isHovering = false
    @State private var showPreview = false
    @State private var isDropTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                ThumbnailView(wallpaper: wallpaper, provider: appState.thumbnails)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .overlay(alignment: .topLeading) {
                HStack(spacing: 4) {
                    Text("#\(index + 1)")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.black.opacity(0.55), in: Capsule())
                    PillBadge(text: wallpaper.kindText, systemImage: wallpaper.kindSymbol)
                }
                .padding(7)
            }
            .overlay(alignment: .bottomLeading) {
                if isHovering {
                    Button {
                        appState.apply(wallpaper)
                    } label: {
                        Label(L10n.t("设为壁纸"), systemImage: "checkmark.circle.fill")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Color.accentColor.opacity(0.95), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .padding(7)
                }
            }

            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(wallpaper.shortName)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    Text(wallpaper.resolutionText)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                if isHovering || totalCount > 1 {
                    HStack(spacing: 2) {
                        Button {
                            move(by: -1)
                        } label: {
                            Image(systemName: "chevron.left").frame(width: 21, height: 24).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(index == 0)
                        .accessibilityLabel(Text(L10n.t("前移一位")))
                        .help(L10n.t("前移一位"))

                        Button {
                            move(by: 1)
                        } label: {
                            Image(systemName: "chevron.right").frame(width: 21, height: 24).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(index >= totalCount - 1)
                        .accessibilityLabel(Text(L10n.t("后移一位")))
                        .help(L10n.t("后移一位"))
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .opacity(isHovering ? 1 : 0.75)
                }
                Button {
                    appState.removeFromPlaylist(wallpaper.id, playlistID: playlist.id)
                } label: {
                    Image(systemName: "minus.circle")
                        .frame(width: 22, height: 24).contentShape(Rectangle())
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(L10n.t("从播放列表移除")))
                .help(L10n.t("从播放列表移除"))
            }
            .padding(.horizontal, 3)
            .padding(.bottom, 2)
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(isDropTargeted ? Color.accentColor : Color.primary.opacity(0.07), lineWidth: isDropTargeted ? 2 : 1)
        )
        .onDrag {
            NSItemProvider(object: wallpaper.id.uuidString as NSString)
        }
        .onDrop(of: [UTType.utf8PlainText.identifier], isTargeted: $isDropTargeted) { providers in
            guard let provider = providers.first else { return false }
            provider.loadObject(ofClass: NSString.self) { object, _ in
                guard let raw = object as? String, let id = UUID(uuidString: raw), id != wallpaper.id else { return }
                Task { @MainActor in
                    appState.movePlaylistWallpaper(id, playlistID: playlist.id, to: index)
                }
            }
            return true
        }
        .onHover { hovering in
            isHovering = hovering
        }
        .onTapGesture(count: 2) {
            appState.apply(wallpaper)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: Text(L10n.t("查看大图"))) {
            showPreview = true
        }
        .accessibilityAction(named: Text(L10n.t("设为桌面壁纸"))) {
            appState.apply(wallpaper)
        }
        .accessibilityAction(named: Text(L10n.t("前移一位"))) {
            if index > 0 { move(by: -1) }
        }
        .accessibilityAction(named: Text(L10n.t("后移一位"))) {
            if index < totalCount - 1 { move(by: 1) }
        }
        .accessibilityAction(named: Text(L10n.t("移到最前"))) {
            if index > 0 { move(to: 0) }
        }
        .accessibilityAction(named: Text(L10n.t("从播放列表移除"))) {
            appState.removeFromPlaylist(wallpaper.id, playlistID: playlist.id)
        }
        .sheet(isPresented: $showPreview) {
            WallpaperPreviewView(wallpaper: wallpaper, navigationIDs: playlist.wallpaperIDs)
                .environmentObject(appState)
        }
        .contextMenu {
            Button {
                showPreview = true
            } label: {
                Label(L10n.t("查看大图"), systemImage: "eye")
            }
            Button {
                appState.apply(wallpaper)
            } label: {
                Label(L10n.t("设为桌面壁纸"), systemImage: "photo")
            }
            if totalCount > 1 {
                Divider()
                Button {
                    move(by: -1)
                } label: {
                    Label(L10n.t("前移一位"), systemImage: "arrow.left")
                }
                .disabled(index == 0)
                Button {
                    move(by: 1)
                } label: {
                    Label(L10n.t("后移一位"), systemImage: "arrow.right")
                }
                .disabled(index >= totalCount - 1)
                Button {
                    move(to: 0)
                } label: {
                    Label(L10n.t("移到最前"), systemImage: "arrow.left.to.line")
                }
                .disabled(index == 0)
            }
            Divider()
            Button {
                appState.revealInFinder(wallpaper)
            } label: {
                Label(L10n.t("在访达中显示"), systemImage: "folder")
            }
            Divider()
            Button(role: .destructive) {
                appState.removeFromPlaylist(wallpaper.id, playlistID: playlist.id)
            } label: {
                Label(L10n.t("从播放列表移除"), systemImage: "minus.circle")
            }
        }
    }
    private func move(to target: Int) {
        let clamped = max(0, min(totalCount - 1, target))
        guard clamped != index else { return }
        appState.movePlaylistWallpaper(wallpaper.id, playlistID: playlist.id, to: clamped)
        AccessibilitySupport.announce(L10n.t("已移到第 %@ 位", String(clamped + 1)))
    }

    private func move(by offset: Int) {
        move(to: index + offset)
    }
}

// MARK: - 添加壁纸弹窗

struct AddWallpapersSheet: View {
    let playlistID: UUID?
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    private var playlist: Playlist? {
        guard let playlistID else { return nil }
        return appState.playlists.first { $0.id == playlistID }
    }

    @State private var query = ""
    @State private var selection = Set<UUID>()

    var body: some View {
        let existing = Set(playlist?.wallpaperIDs ?? [])
        let available = appState.filteredWallpapers(filter: .all, query: query).filter { !existing.contains($0.id) }
        let selected = selection.subtracting(existing).intersection(appState.wallpaperIndex.keys)
        return VStack(alignment: .leading, spacing: 14) {
            Text(L10n.t("添加壁纸到「%@」", playlist?.name ?? L10n.t("播放列表")))
                .font(.system(size: 17, weight: .semibold)).lineLimit(1).truncationMode(.middle)
            HStack(spacing: 12) {
                InlineSearchField(text: $query, prompt: L10n.t("搜索壁纸"))
                Button(L10n.t("全选")) { selection.formUnion(available.map(\.id)) }
                    .disabled(available.isEmpty)
                Button(L10n.t("取消选择")) { selection.removeAll() }.disabled(selected.isEmpty)
            }
            if available.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: query.isEmpty ? "checkmark.circle" : "magnifyingglass")
                        .font(.system(size: 30)).foregroundStyle(DG.indigo)
                    Text(query.isEmpty ? L10n.t("壁纸库里的壁纸都已经在这个播放列表里了") : L10n.t("未找到匹配的壁纸"))
                        .font(.system(size: 13)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 152), spacing: 12)], spacing: 12) {
                        ForEach(available) { item in
                            let chosen = selected.contains(item.id)
                            Button {
                                if !selection.insert(item.id).inserted { selection.remove(item.id) }
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    ThumbnailView(wallpaper: item, provider: appState.thumbnails)
                                        .aspectRatio(16 / 9, contentMode: .fit)
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        .overlay(alignment: .topTrailing) {
                                            Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                                                .font(.system(size: 18, weight: .semibold))
                                                .foregroundStyle(.white, chosen ? DG.indigo : .clear)
                                                .background(.black.opacity(0.35), in: Circle()).padding(7)
                                        }
                                    Text(item.shortName).font(.system(size: 12, weight: .medium)).lineLimit(1)
                                }
                                .padding(6)
                                .background(chosen ? DG.indigo.opacity(0.10) : Color.primary.opacity(0.04),
                                            in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .strokeBorder(chosen ? DG.indigo : Color.clear, lineWidth: 1.5))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(chosen ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 3)
                }
                .id(query)
            }
            Divider()
            HStack {
                Text(L10n.t("已选择 %@ 张", String(selected.count))).font(.system(size: 12.5)).foregroundStyle(.secondary)
                Spacer()
                Button(L10n.t("取消")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L10n.t("添加壁纸")) {
                    guard let playlist else { return }
                    let ids = appState.filteredWallpapers(filter: .all).compactMap { selected.contains($0.id) ? $0.id : nil }
                    let count = appState.addToPlaylist(ids, playlistID: playlist.id)
                    appState.scheduleToast(L10n.t("已将 %@ 张壁纸加入「%@」", String(count), playlist.name))
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(selected.isEmpty || playlist == nil)
            }
        }
        .padding(20)
        .frame(width: 624, height: 510)
        .background(WindowBackground())
    }
}
