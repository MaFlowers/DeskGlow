import SwiftUI

struct LibraryView: View {
    @EnvironmentObject private var appState: AppState
    @State private var searchText = ""
    @AppStorage("library.sort") private var sort: LibrarySort = .nameAscending
    @AppStorage("library.density") private var density: GridDensity = .regular
    @State private var aspectFilter: LibraryAspectFilter = .all
    @State private var isSelecting = false
    @State private var selection = Set<UUID>()
    @State private var showDeleteSelectionConfirm = false
    @State private var showBatchTagSheet = false
    @State private var showDuplicates = false
    @State private var showStats = false
    @State private var keyMonitor: Any?
    @State private var preview: LibraryPreview?
    @State private var hostingWindow: NSWindow?
    @State private var gridAvailableWidth: Double = 900
    @State private var scrollProxy: ScrollViewProxy?
    @FocusState private var isSearchFocused: Bool
    @AppStorage("hasDismissedLibraryHint") private var hasDismissedLibraryHint = false

    private var isModalPresentedLocally: Bool {
        showBatchTagSheet || showDuplicates || showStats || preview != nil
            || showDeleteSelectionConfirm || !appState.hasCompletedOnboarding
    }

    private var columnCount: Int {
        KeyboardNavigationPolicy.columnCount(availableWidth: gridAvailableWidth, minimumItemWidth: density.minimumWidth, spacing: 16)
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(minimum: 0), spacing: 16, alignment: .top), count: columnCount)
    }

    private var visibleSelection: [UUID] {
        guard isSelecting else { return [] }
        return visibleWallpapers.compactMap { selection.contains($0.id) ? $0.id : nil }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.6)
            if !appState.wallpapers.isEmpty {
                if isSelecting { selectionBar }
                else { toolbar }
            }
            libraryContent
        }
        .background(WindowBackground())
        .onChange(of: visibleSelection) { ids in
            if isSelecting { selection.formIntersection(ids) }
        }
        .onChange(of: appState.wallpapers.isEmpty) { empty in
            if empty { isSelecting = false; selection.removeAll() }
        }
        .onChange(of: appState.requestedPreviewID) { _ in openRequestedPreview() }
        .onAppear { openRequestedPreview() }
        .sheet(isPresented: $showBatchTagSheet) {
            BatchTagSheet(selection: Set(visibleSelection)) { tags, add in
                appState.updateTags(tags, adding: add, to: Set(visibleSelection))
            }
            .environmentObject(appState)
        }
        .sheet(isPresented: $showDuplicates) {
            DuplicateFinderSheet()
                .environmentObject(appState)
        }
        .sheet(isPresented: $showStats) {
            UsageStatsSheet()
                .environmentObject(appState)
        }
        .sheet(item: $preview) { request in
            WallpaperPreviewView(wallpaper: request.item, navigationIDs: request.ids)
                .environmentObject(appState)
        }
        .background(
            WindowAccessor { window in
                if hostingWindow !== window { hostingWindow = window }
            }
            .frame(width: 0, height: 0)
        )
        .onAppear { installKeyMonitor() }
        .onDisappear { removeKeyMonitor() }
    }

    private func openRequestedPreview() {
        guard let id = appState.requestedPreviewID else { return }
        appState.requestedPreviewID = nil
        guard let item = appState.wallpaper(id: id) else { return }
        clearFilters()
        openPreview(item)
    }

    private func openPreview(_ item: Wallpaper) {
        appState.selectedWallpaperID = item.id
        preview = LibraryPreview(item: item, ids: visibleWallpapers.map(\.id))
    }

    // MARK: - 键盘导航

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { event in
            handleKeyDown(event)
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }

    /// 返回 nil 表示吞掉事件（已处理），否则交还给系统响应链。
    private func handleKeyDown(_ event: NSEvent) -> NSEvent? {
        guard [3, 36, 49, 53, 76, 123, 124, 125, 126, 0].contains(event.keyCode) else { return event }
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        var modifiers: KeyboardNavigationPolicy.KeyModifiers = []
        if flags.contains(.command) { modifiers.insert(.command) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.shift) { modifiers.insert(.shift) }

        let mainWindow = hostingWindow ?? NSApp.mainWindow
        let windowMatch = mainWindow != nil
            && (event.window === mainWindow || event.window == nil && NSApp.keyWindow === mainWindow)
            && mainWindow?.isKeyWindow == true

        // 让弹窗内的方向键正常工作：只要当前有打开的模态窗口/Sheet，主窗口策略自然返回 passThrough
        let responderKind = AccessibilitySupport.classifyResponder(NSApp.keyWindow?.firstResponder)
        guard windowMatch, !isModalPresentedLocally, !AccessibilitySupport.hasOpenSheetOrModal(in: mainWindow) else { return event }
        if event.keyCode == 0, modifiers == .command, responderKind == .canvas, !isSearchFocused, isSelecting {
            selection = Set(visibleWallpapers.map(\.id))
            return nil
        }
        if responderKind == .textInput && event.keyCode != KeyboardNavigationPolicy.escapeKeyCode &&
            event.keyCode != KeyboardNavigationPolicy.findFKeyCode { return event }
        if let editor = NSApp.keyWindow?.firstResponder as? NSTextView, editor.hasMarkedText() { return event }
        let items = visibleWallpapers
        let selectedIndex = appState.selectedWallpaperID.flatMap { id in items.firstIndex(where: { $0.id == id }) }

        let context = KeyboardNavigationPolicy.Context(
            isLibrarySection: appState.sidebarSection == .library,
            isMainWindowKey: windowMatch,
            hasOpenSheetOrModal: false,
            hasOpenMenu: false,
            hasModifiers: !modifiers.isEmpty && !(modifiers == .command && event.keyCode == KeyboardNavigationPolicy.findFKeyCode),
            responder: responderKind,
            itemCount: items.count,
            columnCount: columnCount,
            selectedIndex: selectedIndex,
            hasSearchText: !searchText.isEmpty,
            isSearchFocused: isSearchFocused
        )

        // 多选模式下按 Esc 退出多选
        if event.keyCode == KeyboardNavigationPolicy.escapeKeyCode,
           isSelecting,
           context.responder != .textInput,
           !context.hasOpenSheetOrModal,
           context.isMainWindowKey,
           context.isLibrarySection {
            isSelecting = false
            selection.removeAll()
            return nil
        }

        switch KeyboardNavigationPolicy.action(forKeyCode: event.keyCode, modifiers: modifiers, context: context) {
        case .passThrough:
            return event
        case .select(let index):
            appState.selectedWallpaperID = items[index].id
            // 仅在键盘导航时滚动到可见位置（鼠标点击卡片不触发跳动）
            scrollProxy?.scrollTo(items[index].id, anchor: nil)
            // 让读屏用户听到当前选中项
            AccessibilitySupport.announce(L10n.t("%@（%@ / %@）", items[index].shortName, String(index + 1), String(items.count)))
            return nil
        case .previewSelection:
            if let index = selectedIndex {
                if isSelecting { toggleSelection(items[index].id) }
                else { openPreview(items[index]) }
            }
            return nil
        case .applySelection:
            if let index = selectedIndex {
                if isSelecting { toggleSelection(items[index].id) }
                else { appState.apply(items[index]) }
            }
            return nil
        case .focusSearch:
            appState.sidebarSection = .library
            isSearchFocused = true
            return nil
        case .clearSearchAndUnfocus:
            if !searchText.isEmpty { searchText = "" }
            isSearchFocused = false
            NSApp.keyWindow?.makeFirstResponder(nil)
            return nil
        }
    }

    // MARK: - 顶部栏

    private var header: some View {
        PageHeader(title: headerTitle, subtitle: headerSubtitle) {
            if !appState.wallpapers.isEmpty {
                searchField
                Button {
                    isSelecting.toggle()
                    selection.removeAll()
                    isSearchFocused = false
                } label: {
                    Label(isSelecting ? L10n.t("完成") : L10n.t("多选"),
                          systemImage: isSelecting ? "checkmark.circle.fill" : "checkmark.circle")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(isSelecting ? DG.indigo : Color.primary)
                        .padding(.horizontal, 11)
                        .frame(height: 33)
                        .background(isSelecting ? DG.indigo.opacity(0.12) : Color.primary.opacity(0.055),
                                    in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(isSelecting ? L10n.t("退出多选") : L10n.t("多选壁纸")))
                .accessibilityAddTraits(isSelecting ? [.isSelected] : [])
                .help(isSelecting ? L10n.t("退出多选") : L10n.t("多选壁纸"))
                Button { appState.importFromPanel() } label: {
                    if appState.isImporting {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small).colorScheme(.dark)
                            Text(L10n.t("正在导入…"))
                        }
                    } else {
                        Label(L10n.t("action.import"), systemImage: "plus")
                    }
                }
                .buttonStyle(PrimaryActionStyle())
                .disabled(appState.isImporting)
                .help(L10n.t("导入图片、视频或文件夹（也可以直接拖进窗口）"))
            }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 15) {
            filterMenu
            if appState.libraryFilter != .recent {
                Menu {
                    Picker(L10n.t("排序"), selection: $sort) {
                        ForEach(LibrarySort.allCases) { option in
                            Text(option.label).tag(option)
                        }
                    }.pickerStyle(.inline)
                } label: {
                    toolbarLabel(sort.label, symbol: "arrow.up.arrow.down")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel(Text(L10n.t("排序")))
                .accessibilityValue(Text(sort.label))
            }
            if hasFilters {
                Button { clearFilters() } label: {
                    Label(L10n.t("清除筛选"), systemImage: "xmark.circle.fill")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(DG.indigo)
                }
                .buttonStyle(.plain)
                .help(L10n.t("清除筛选"))
            } else if !hasDismissedLibraryHint && !isSelecting {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 5) {
                        Text(L10n.t("双击应用 · 空格预览"))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                        Button { hasDismissedLibraryHint = true } label: {
                            Image(systemName: "xmark").font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.secondary).frame(width: 18, height: 18)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(L10n.t("不再显示")))
                    }
                    .fixedSize()
                    Color.clear.frame(width: 0, height: 0)
                }
            }
            Spacer(minLength: 4)
            HStack(spacing: 1) {
                ForEach(GridDensity.allCases) { size in
                    Button { density = size } label: {
                        Image(systemName: size.symbol)
                            .font(.system(size: 13, weight: .medium))
                            .frame(width: 30, height: 24)
                            .foregroundStyle(size == density ? DG.indigo : Color.secondary)
                            .background(size == density ? Color(nsColor: .controlBackgroundColor) : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(size.label))
                    .accessibilityAddTraits(size == density ? [.isSelected] : [])
                    .help(size.label)
                }
            }
            .padding(2)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            Menu {
                Button { appState.importFromPasteboard() } label: {
                    Label(L10n.t("从剪贴板导入"), systemImage: "doc.on.clipboard")
                }
                Button { appState.openLibraryFolderInFinder() } label: {
                    Label(L10n.t("在访达中打开壁纸库"), systemImage: "folder")
                }
                Divider()
                Button { showDuplicates = true } label: {
                    Label(L10n.t("查找重复壁纸…"), systemImage: "square.on.square")
                }
                Button { showStats = true } label: {
                    Label(L10n.t("使用统计…"), systemImage: "chart.bar")
                }
                Button { appState.analyzeDominantColors(forceAll: true) } label: {
                    Label(L10n.t("重新分析全部主色调"), systemImage: "paintpalette")
                }.disabled(appState.isExtractingColors)
                Button { appState.rescanLibrary() } label: {
                    Label(L10n.t("重新扫描壁纸库"), systemImage: "arrow.clockwise")
                }.disabled(appState.isScanningLibrary)
            } label: {
                Image(systemName: "ellipsis.circle").font(.system(size: 15))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel(Text(L10n.t("壁纸库工具")))
            .help(L10n.t("壁纸库工具"))
        }
        .lineLimit(1)
        .padding(.horizontal, 24)
        .frame(height: 54)
    }

    private var filterMenu: some View {
        Menu {
            Picker(L10n.t("筛选"), selection: $aspectFilter) {
                ForEach(LibraryAspectFilter.allCases) { option in Text(option.label).tag(option) }
            }.pickerStyle(.inline)
            Divider()
            if !appState.allTags.isEmpty {
                Menu(L10n.t("标签")) {
                    ForEach(appState.allTags, id: \.self) { tag in
                        Button { appState.libraryFilter = .tag(tag) } label: {
                            Label(tag, systemImage: appState.libraryFilter == .tag(tag) ? "checkmark" : "tag")
                        }
                    }
                }
            }
            Menu(L10n.t("色系")) {
                ForEach(ColorFamily.allCases) { family in
                    let count = appState.catalog.colorCounts[family, default: 0]
                    Button { appState.libraryFilter = .color(family) } label: {
                        Label("\(family.label) · \(count)", systemImage: appState.libraryFilter == .color(family) ? "checkmark" : "circle.fill")
                    }.disabled(count == 0)
                }
            }
            Button { appState.libraryFilter = .unused } label: {
                Label(L10n.t("仅显示未使用的壁纸"), systemImage: appState.libraryFilter == .unused ? "checkmark" : "tray")
            }
            Button(L10n.t("清除筛选")) { clearFilters() }.disabled(!hasFilters)
        } label: {
            toolbarLabel(aspectFilter == .all ? L10n.t("筛选") : aspectFilter.label,
                         symbol: "line.3.horizontal.decrease.circle")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(Text(L10n.t("筛选")))
        .accessibilityValue(Text(aspectFilter.label))
    }

    private func toolbarLabel(_ title: String, symbol: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
            Text(title)
            Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
        }
        .font(.system(size: 12.5, weight: .medium))
        .foregroundStyle(.secondary)
    }

    private var hasFilters: Bool {
        aspectFilter != .all || !searchText.isEmpty || appState.libraryFilter != .all
    }

    private func clearFilters() {
        appState.libraryFilter = .all
        searchText = ""
        aspectFilter = .all
        isSearchFocused = false
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            TextField(L10n.t("library.search"), text: $searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($isSearchFocused)
                .accessibilityLabel(Text(L10n.t("搜索壁纸")))
            if searchText.isEmpty && !isSearchFocused {
                Text("⌘F").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
            } else if !searchText.isEmpty {
                Button {
                    searchText = ""
                    isSearchFocused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(L10n.t("清除搜索")))
                .help(L10n.t("清除搜索"))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(minWidth: 155, idealWidth: 218, maxWidth: 254, minHeight: 33)
        .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(isSearchFocused ? DG.indigo.opacity(0.75) : DG.hairline, lineWidth: isSearchFocused ? 1.5 : 0.5)
        )
    }

    private var headerTitle: String {
        switch appState.libraryFilter {
        case .all: return L10n.t("sidebar.all")
        case .recent: return L10n.t("sidebar.recent")
        case .favorites: return L10n.t("sidebar.favorites")
        case .images: return L10n.t("sidebar.images")
        case .videos: return L10n.t("sidebar.videos")
        case .folder(let name): return name.isEmpty ? L10n.t("未分类") : name
        case .tag(let tag): return L10n.t("标签：%@", tag)
        case .color(let family): return L10n.t("色系：%@", family.label)
        case .unused: return L10n.t("sidebar.unused")
        }
    }

    private var headerSubtitle: String {
        if appState.wallpapers.isEmpty { return L10n.t("图片与视频 · 本地壁纸库") }
        if hasFilters {
            return L10n.t("显示 %@ 张，共 %@ 张", String(visibleWallpapers.count), String(appState.wallpapers.count))
        }
        return L10n.t("%@ 张静态 · %@ 张动态", String(appState.imageCount), String(appState.videoCount))
    }

    private var visibleWallpapers: [Wallpaper] {
        appState.filteredWallpapers(query: searchText, aspect: aspectFilter, sort: sort)
    }

    @ViewBuilder
    private var libraryContent: some View {
        if appState.wallpapers.isEmpty {
            if appState.isScanningLibrary {
                ProgressView(appState.isImporting ? L10n.t("正在导入…") : L10n.t("正在更新壁纸库"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                LibraryEmptyView()
            }
        } else if visibleWallpapers.isEmpty {
            EmptyStateView(
                symbol: "magnifyingglass", title: L10n.t("没有符合条件的壁纸"),
                message: searchText.isEmpty ? L10n.t("这个分类下还没有壁纸。") : L10n.t("换个关键词试试，或者清空搜索。"),
                actionTitle: L10n.t("清除筛选"), action: { clearFilters() }
            )
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
                        ForEach(visibleWallpapers) { item in
                            WallpaperCard(
                                wallpaper: item,
                                isSelecting: isSelecting,
                                isSelected: selection.contains(item.id),
                                onToggleSelect: { toggleSelection(item.id) },
                                onFocus: { isSearchFocused = false; appState.selectedWallpaperID = item.id },
                                onPreview: { openPreview(item) }
                            )
                            .id(item.id)
                        }
                    }
                    .background(GeometryReader { geometry in
                        Color.clear.onAppear { gridAvailableWidth = geometry.size.width }
                            .onChange(of: geometry.size.width) { gridAvailableWidth = $0 }
                    })
                    .padding(.horizontal, 24)
                    .padding(.top, 2)
                    .padding(.bottom, 34)
                }
                .onAppear { scrollProxy = proxy }
                .onChange(of: appState.libraryFilter) { _ in scrollToFirst(proxy) }
                .onChange(of: aspectFilter) { _ in scrollToFirst(proxy) }
                .onChange(of: searchText) { _ in scrollToFirst(proxy) }
                .onChange(of: sort) { _ in scrollToFirst(proxy) }
            }
        }
    }

    private func scrollToFirst(_ proxy: ScrollViewProxy) {
        if let first = visibleWallpapers.first { proxy.scrollTo(first.id, anchor: .top) }
    }

    // MARK: - 多选

    private var selectionBar: some View {
        let selected = Set(visibleSelection)
        let allFavorites = !selected.isEmpty && selected.isSubset(of: appState.favorites)
        return HStack(spacing: 10) {
            Text(L10n.t("已选择 %@ 张", String(selected.count)))
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(DG.indigo)
                .monospacedDigit()
            Button(L10n.t("全选")) { selection = Set(visibleWallpapers.map(\.id)) }
            Button(L10n.t("反选")) { selection = Set(visibleWallpapers.map(\.id)).subtracting(selection) }
            Button(L10n.t("取消选择")) { selection.removeAll() }
                .disabled(selected.isEmpty)
            Spacer(minLength: 0)
            Group {
                Menu {
                    ForEach(appState.playlists) { playlist in
                        Button(playlist.name) {
                            let count = appState.addToPlaylist(visibleSelection, playlistID: playlist.id)
                            appState.scheduleToast(L10n.t("已将 %@ 张壁纸加入「%@」", String(count), playlist.name))
                            selection.removeAll()
                        }
                    }
                    Divider()
                    Button {
                        let playlist = appState.createPlaylist(named: "", wallpaperIDs: visibleSelection)
                        appState.scheduleToast(L10n.t("已创建「%@」并加入 %@ 张壁纸", playlist.name, String(playlist.wallpaperIDs.count)))
                        selection.removeAll()
                    } label: {
                        Label(L10n.t("新建播放列表并添加"), systemImage: "plus.circle")
                    }
                } label: { Label(L10n.t("加入播放列表"), systemImage: "text.badge.plus") }
                .fixedSize()
                Button {
                    appState.setFavorites(selected, enabled: !allFavorites)
                    selection.removeAll()
                } label: {
                    Label(allFavorites ? L10n.t("取消收藏") : L10n.t("批量收藏"), systemImage: allFavorites ? "heart.slash" : "heart")
                }
                .labelStyle(.iconOnly)
                .help(allFavorites ? L10n.t("取消收藏") : L10n.t("批量收藏"))
                Button { showBatchTagSheet = true } label: { Label(L10n.t("批量标签"), systemImage: "tag") }
                    .labelStyle(.iconOnly)
                    .help(L10n.t("批量标签"))
                Menu {
                    ForEach(0...5, id: \.self) { value in
                        Button(value == 0 ? L10n.t("清除评分") : String(repeating: "★", count: value)) {
                            appState.setRating(value, for: visibleSelection)
                            appState.scheduleToast(value == 0 ? L10n.t("已清除 %@ 张壁纸的评分", String(selected.count))
                                : L10n.t("已将 %@ 张壁纸评为 %@ 星", String(selected.count), String(value)))
                            selection.removeAll()
                        }
                    }
                } label: { Label(L10n.t("批量评分"), systemImage: "star") }
                .labelStyle(.iconOnly)
                .fixedSize()
                .help(L10n.t("批量评分"))
                Button(role: .destructive) { showDeleteSelectionConfirm = true } label: {
                    Label(L10n.t("移除所选"), systemImage: "trash")
                }
                .labelStyle(.iconOnly)
                .help(L10n.t("移除所选"))
            }
            .disabled(selected.isEmpty)
        }
        .controlSize(.small)
        .lineLimit(1)
        .padding(.horizontal, 12)
        .frame(height: 38)
        .background(DG.indigo.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(.horizontal, 24)
        .padding(.vertical, 10)
        .alert(L10n.t("移除所选壁纸？"), isPresented: $showDeleteSelectionConfirm) {
            Button(L10n.t("取消"), role: .cancel) {}
            Button(L10n.t("移除"), role: .destructive) {
                appState.removeFromLibrary(visibleSelection.compactMap { appState.wallpaper(id: $0) })
                selection.removeAll()
            }
        } message: {
            Text(L10n.t("将移除 %@ 张壁纸。图库副本会被删除，订阅文件只移除引用。可在提示条中撤销。", String(visibleSelection.count)))
        }
    }

    private func toggleSelection(_ id: UUID) {
        appState.selectedWallpaperID = id
        if !selection.insert(id).inserted { selection.remove(id) }
    }
}

private struct LibraryPreview: Identifiable {
    let item: Wallpaper
    let ids: [UUID]
    var id: UUID { item.id }
}

private enum GridDensity: String, CaseIterable, Identifiable {
    case compact, regular, large
    var id: String { rawValue }

    var minimumWidth: Double {
        switch self {
        case .compact: return 166
        case .regular: return 220
        case .large: return 306
        }
    }

    var symbol: String {
        switch self {
        case .compact: return "square.grid.3x3.fill"
        case .regular: return "square.grid.2x2.fill"
        case .large: return "rectangle.fill"
        }
    }

    var label: String {
        switch self {
        case .compact: return L10n.t("小缩略图")
        case .regular: return L10n.t("中缩略图")
        case .large: return L10n.t("大缩略图")
        }
    }
}
