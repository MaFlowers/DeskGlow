import SwiftUI
import AppKit
import Combine
import UniformTypeIdentifiers

struct CurrentDesktopView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: L10n.t("sidebar.current"), subtitle: L10n.t("current.subtitle"))
            Divider().opacity(0.6)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if appState.wallpapers.isEmpty {
                        EmptyStateView(
                            symbol: "display",
                            title: L10n.t("还没有可用的壁纸"),
                            message: L10n.t("先到壁纸库导入一些图片或视频，然后回到这里为每块显示器挑选壁纸、开启自动轮换。"),
                            actionTitle: L10n.t("导入壁纸"),
                            action: { appState.importFromPanel() }
                        )
                        .frame(minHeight: 360)
                    } else {
                        NowPlayingCard()
                        displaySection
                        rotationSection
                        scheduleSection
                        performanceSection
                        interactiveSection
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 18)
                .padding(.bottom, 36)
            }
        }
        .background(WindowBackground())
    }

    // MARK: - 显示器

    private var displaySection: some View {
        PanelCard(
            title: L10n.t("显示器"),
            systemImage: "display.2",
            subtitle: appState.displays.count > 1 ? appState.displayMode.detail : nil
        ) {
            if appState.displays.count > 1 || appState.displayMode != .mirror {
                Picker(L10n.t("展示模式"), selection: Binding(
                    get: { appState.displayMode },
                    set: { appState.setDisplayMode($0) }
                )) {
                    ForEach(DisplayMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityLabel(Text(L10n.t("展示模式")))

            }
            if appState.displays.count > 1 {
                DisplayLayoutMap()
                    .padding(.top, 2)
            }

            VStack(spacing: 10) {
                ForEach(appState.displays) { display in
                    DisplayCard(display: display, isFocused: appState.displayMode == .custom && appState.displays.count > 1 && appState.focusedDisplayID == display.id)
                }
            }
            .padding(.top, 2)

            if appState.displays.count <= 1 && appState.displayMode == .custom {
                Text(L10n.t("当前只检测到一块显示器，连接外接显示器后可以为每块屏幕单独指定壁纸。"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
            if appState.displays.count > 1 && appState.displayMode == .extend {
                Text(L10n.t("跨屏延展仅支持静态图片：壁纸会按所有显示器的相对位置拼接铺满；视频壁纸会退化为每块屏幕播放同一张壁纸。"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - 自动轮换

    private var rotationSection: some View {
        PanelCard(
            title: L10n.t("自动轮换"),
            systemImage: "arrow.triangle.2.circlepath",
            subtitle: L10n.t("按设定的时间间隔自动更换桌面壁纸，可选按顺序或随机播放。")
        ) {
            RotationStatusRow()

            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(L10n.t("轮换间隔"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Picker(L10n.t("轮换间隔"), selection: Binding(
                        get: { appState.rotationInterval },
                        set: { appState.setRotationInterval($0) }
                    )) {
                        ForEach(RotationInterval.allCases) { interval in
                            Text(interval.label).tag(interval)
                        }
                    }
                    .labelsHidden()
                    .accessibilityLabel(Text(L10n.t("轮换间隔")))
                    .frame(width: 160)
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text(L10n.t("播放顺序"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Picker(L10n.t("播放顺序"), selection: Binding(
                        get: { appState.rotationOrder },
                        set: { appState.setRotationOrder($0) }
                    )) {
                        ForEach(RotationOrder.allCases) { order in
                            Text(order.label).tag(order)
                        }
                    }
                    .labelsHidden()
                    .accessibilityLabel(Text(L10n.t("播放顺序")))
                    .frame(width: 140)
                    .help(appState.rotationOrder == .ratingWeighted ? L10n.t("优先轮换评分高的壁纸，同分随机") : L10n.t("按顺序或随机切换"))
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text(L10n.t("轮换范围"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Menu {
                        Button {
                            appState.setRotationPlaylist(nil)
                        } label: {
                            if appState.rotationPlaylistID == nil {
                                Label(L10n.t("全部壁纸（%@）", String(appState.wallpapers.count)), systemImage: "checkmark")
                            } else {
                                Text(L10n.t("全部壁纸（%@）", String(appState.wallpapers.count)))
                            }
                        }
                        if !appState.playlists.isEmpty {
                            Divider()
                            ForEach(appState.playlists) { playlist in
                                Button {
                                    appState.setRotationPlaylist(playlist.id)
                                } label: {
                                    if appState.rotationPlaylistID == playlist.id {
                                        Label("\(playlist.name)（\(playlist.wallpaperIDs.count)）", systemImage: "checkmark")
                                    } else {
                                        Text("\(playlist.name)（\(playlist.wallpaperIDs.count)）")
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text(appState.activePlaylist?.name ?? L10n.t("全部壁纸"))
                                .lineLimit(1)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .font(.system(size: 12.5))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .frame(width: 160, alignment: .leading)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .accessibilityLabel(Text(L10n.t("轮换范围")))
                    .accessibilityValue(Text(appState.activePlaylist?.name ?? L10n.t("全部壁纸")))
                }
            }
            .padding(.top, 2)

            HStack(spacing: 10) {
                Button {
                    appState.rotateNow()
                } label: {
                    Label(L10n.t("立即切换下一张"), systemImage: "forward.end.fill")
                }
                .controlSize(.regular)

                Text(rotationQueueSummary)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var rotationQueueSummary: String {
        let queue = appState.rotationQueue
        if queue.isEmpty {
            return L10n.t("当前轮换范围内没有壁纸")
        }
        if queue.count == 1 {
            return L10n.t("轮换范围内只有 1 张壁纸，至少需要 2 张才能切换")
        }
        return L10n.t("轮换范围共 %@ 张壁纸", String(queue.count))
    }

    // MARK: - 按时间段切换

    private var scheduleSection: some View {
        PanelCard(
            title: L10n.t("按时间段切换"),
            systemImage: "clock.arrow.circlepath",
            subtitle: L10n.t("为清晨、白天、傍晚、夜间分别指定壁纸，DeskGlow 会在对应时段自动切换。")
        ) {
            let currentSlot = TimeSlot.current(startHours: appState.scheduleStartHours)
            SettingToggleRow(
                title: L10n.t("开启时间段切换"),
                subtitle: L10n.t("当前时段：%@（%@）", String(currentSlot.label), String(TimeSlot.rangeText(for: currentSlot, startHours: appState.scheduleStartHours))),
                isOn: Binding(
                    get: { appState.scheduleEnabled },
                    set: { appState.setScheduleEnabled($0) }
                )
            )

            VStack(spacing: 8) {
                ForEach(TimeSlot.allCases) { slot in
                    HStack(spacing: 10) {
                        Image(systemName: slot.symbol)
                            .font(.system(size: 13))
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 20)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(slot.label)
                                .font(.system(size: 13, weight: .medium))
                            Text(TimeSlot.rangeText(for: slot, startHours: appState.scheduleStartHours))
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        if TimeSlot.current(startHours: appState.scheduleStartHours) == slot {
                            Text(L10n.t("当前"))
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Color.accentColor)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.accentColor.opacity(0.12), in: Capsule())
                        }
                        startHourMenu(for: slot)
                        if !appState.playlists.isEmpty {
                            schedulePlaylistMenu(for: slot)
                        }
                        WallpaperPickerMenu(
                            title: slot.label,
                            selectedID: appState.scheduleWallpapers[slot]
                        ) { id in
                            appState.setScheduleWallpaper(slot, wallpaperID: id)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
            }

            Divider().opacity(0.5)

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.t("周末播放列表"))
                        .font(.system(size: 12.5))
                    Text(L10n.t("周六、周日自动轮换时优先使用该列表"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 10)
                Menu {
                    Button {
                        appState.setWeekendPlaylist(nil)
                    } label: {
                        Label(L10n.t("不使用"), systemImage: appState.weekendPlaylistID == nil ? "checkmark" : "calendar")
                    }
                    if !appState.playlists.isEmpty {
                        Divider()
                        ForEach(appState.playlists) { playlist in
                            Button {
                                appState.setWeekendPlaylist(playlist.id)
                            } label: {
                                Label("\(playlist.name)（\(playlist.wallpaperIDs.count)）",
                                      systemImage: appState.weekendPlaylistID == playlist.id ? "checkmark" : "calendar")
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(weekendPlaylistName)
                            .font(.system(size: 12))
                            .lineLimit(1)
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

            SettingToggleRow(
                title: L10n.t("夜间时段调暗壁纸"),
                subtitle: L10n.t("夜间时段给壁纸叠加一层轻微暗色，减少夜间刺眼"),
                isOn: Binding(
                    get: { appState.nightDimEnabled },
                    set: { appState.setNightDim($0) }
                )
            )

            HStack {
                Button {
                    appState.resetScheduleStartHours()
                } label: {
                    Label(L10n.t("恢复默认时段"), systemImage: "arrow.uturn.backward")
                }
                .controlSize(.small)
                .disabled(appState.scheduleStartHours == TimeSlot.defaultStartHours)
                Spacer()
                Text(L10n.t("开始时间可自定义，结束时间顺延到下一个时段的开始"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var weekendPlaylistName: String {
        guard let id = appState.weekendPlaylistID,
              let playlist = appState.playlists.first(where: { $0.id == id }) else {
            return L10n.t("不使用")
        }
        return playlist.name
    }

    private func startHourMenu(for slot: TimeSlot) -> some View {
        let current = appState.scheduleStartHours[slot] ?? slot.defaultStartHour
        return Menu {
            ForEach(0..<24, id: \.self) { hour in
                Button {
                    appState.setScheduleStartHour(hour, for: slot)
                } label: {
                    if hour == current {
                        Label(String(format: "%02d:00", hour), systemImage: "checkmark")
                    } else {
                        Text(String(format: "%02d:00", hour))
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "clock")
                    .font(.system(size: 10))
                Text(String(format: "%02d:00", current))
                    .font(.system(size: 12))
                    .monospacedDigit()
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
            )
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(L10n.t("修改「%@」的开始时间", String(slot.label)))
    }

    private func schedulePlaylistMenu(for slot: TimeSlot) -> some View {
        let selectedID = appState.schedulePlaylists[slot]
        let selectedName = selectedID.flatMap { id in appState.playlists.first { $0.id == id }?.name }
        return Menu {
            Button {
                appState.setSchedulePlaylist(slot, playlistID: nil)
            } label: {
                if selectedID == nil {
                    Label(L10n.t("不指定播放列表"), systemImage: "checkmark")
                } else {
                    Text(L10n.t("不指定播放列表"))
                }
            }
            Divider()
            ForEach(appState.playlists) { playlist in
                Button {
                    appState.setSchedulePlaylist(slot, playlistID: playlist.id)
                } label: {
                    if selectedID == playlist.id {
                        Label("\(playlist.name)（\(playlist.wallpaperIDs.count)）", systemImage: "checkmark")
                    } else {
                        Text("\(playlist.name)（\(playlist.wallpaperIDs.count)）")
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "music.note.list")
                    .font(.system(size: 9))
                Text(selectedName ?? L10n.t("播放列表"))
                    .font(.system(size: 11))
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 7, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(selectedName == nil ? Color.secondary : Color.accentColor)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(selectedName == nil ? Color.primary.opacity(0.04) : Color.accentColor.opacity(0.10))
            )
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(L10n.t("进入时段时随机选一张，开启自动轮换后按设定间隔继续切换"))
    }

    // MARK: - 性能

    private var performanceSection: some View {
        PanelCard(
            title: L10n.t("性能与节能"),
            systemImage: "bolt.fill",
            subtitle: L10n.t("动态壁纸在以下场景自动暂停，减少占用和耗电；静态壁纸不受影响。")
        ) {
            SettingToggleRow(
                title: L10n.t("全屏应用时暂停"),
                subtitle: L10n.t("前台应用进入全屏时暂停动态壁纸"),
                isOn: Binding(
                    get: { appState.pauseOnFullscreen },
                    set: { appState.setPauseOnFullscreen($0) }
                )
            )
            Divider().opacity(0.5)
            SettingToggleRow(
                title: L10n.t("使用电池时暂停"),
                subtitle: L10n.t("拔掉电源后自动暂停动态壁纸"),
                isOn: Binding(
                    get: { appState.pauseOnBattery },
                    set: { appState.setPauseOnBattery($0) }
                )
            )
            Divider().opacity(0.5)
            SettingToggleRow(
                title: L10n.t("锁屏时暂停"),
                subtitle: L10n.t("屏幕锁定或休眠时暂停动态壁纸"),
                isOn: Binding(
                    get: { appState.pauseOnBatteryLockScreen },
                    set: { appState.setPauseOnBatteryLockScreen($0) }
                )
            )
            Divider().opacity(0.5)
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.t("当前状态"))
                        .font(.system(size: 13))
                    Text(performanceStatusText)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    appState.togglePause()
                } label: {
                    Label(
                        appState.isManuallyPaused ? L10n.t("恢复播放") : L10n.t("暂停播放"),
                        systemImage: appState.isManuallyPaused ? "play.fill" : "pause.fill"
                    )
                }
                .controlSize(.small)
            }
        }
    }

    private var performanceStatusText: String {
        var parts: [String] = []
        if appState.isOnBattery { parts.append(L10n.t("电池供电")) } else { parts.append(L10n.t("电源适配器供电")) }
        if appState.isFullscreenAppActive { parts.append(L10n.t("检测到全屏应用")) }
        if appState.isScreenLocked { parts.append(L10n.t("屏幕已锁定")) }
        if appState.isManuallyPaused { parts.append(L10n.t("手动暂停")) }
        return parts.joined(separator: " · ")
    }

    // MARK: - 互动效果

    private var interactiveSection: some View {
        PanelCard(
            title: L10n.t("互动效果"),
            systemImage: "cursorarrow.motionlines",
            subtitle: L10n.t("仅作用于静态图片壁纸，壁纸会随鼠标位置产生轻微反馈。")
        ) {
            SettingToggleRow(
                title: L10n.t("鼠标视差"),
                subtitle: L10n.t("壁纸随鼠标移动轻微平移，带来空间层次感"),
                isOn: Binding(
                    get: { appState.parallaxEnabled },
                    set: { appState.setParallax($0) }
                )
            )
            Divider().opacity(0.5)
            SettingToggleRow(
                title: L10n.t("鼠标光晕"),
                subtitle: L10n.t("在鼠标附近叠加柔和的高光"),
                isOn: Binding(
                    get: { appState.glowEnabled },
                    set: { appState.setGlow($0) }
                )
            )
        }
    }
}

// MARK: - 显示器卡片

private struct DisplayCard: View {
    let display: DisplayInfo
    let isFocused: Bool
    @EnvironmentObject private var appState: AppState
    @State private var isDropTargeted = false

    private var assignedWallpaper: Wallpaper? {
        appState.wallpaperForDisplay(display.id)
    }

    private var isIndependent: Bool {
        appState.displayMode == .custom
    }

    private var isFollowingMain: Bool {
        isIndependent && appState.isFollowingMain(display.id)
    }

    private var canFollowMain: Bool {
        !display.isMain && appState.displays.count > 1
    }

    var body: some View {
        HStack(spacing: 14) {
            if appState.displays.count == 1 {
                Image(systemName: "display")
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(DG.indigo)
                    .frame(width: 50, height: 46)
                    .background(DG.indigo.opacity(0.09), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityHidden(true)
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(0.05))
                    if let wallpaper = assignedWallpaper {
                        ThumbnailView(wallpaper: wallpaper, provider: appState.thumbnails)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        if wallpaper.kind == .video {
                            Image(systemName: "play.circle.fill")
                                .font(.system(size: 20))
                                .foregroundStyle(.white.opacity(0.9))
                                .shadow(color: .black.opacity(0.4), radius: 4)
                        }
                    } else {
                        Image(systemName: "display")
                            .font(.system(size: 22))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 112, height: 68)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.accentColor, lineWidth: isDropTargeted ? 2.5 : 0)
                )
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(display.name)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    if display.isMain && appState.displays.count > 1 {
                        Text(L10n.t("主显示器"))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.12), in: Capsule())
                    }
                    if isFollowingMain {
                        Text(L10n.t("跟随主屏"))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.teal)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.teal.opacity(0.14), in: Capsule())
                    }
                    if isFocused {
                        Text(L10n.t("已选中"))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.orange.opacity(0.14), in: Capsule())
                    }
                }
                Text("\(display.resolutionText) · \(display.sizeText) pt")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                if let wallpaper = assignedWallpaper, appState.displays.count > 1 {
                    HStack(spacing: 5) {
                        Image(systemName: wallpaper.kindSymbol)
                            .font(.system(size: 10))
                        Text(isFollowingMain ? L10n.t("跟随主屏：%@", String(wallpaper.shortName)) : wallpaper.shortName)
                            .lineLimit(1)
                    }
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                } else if assignedWallpaper == nil {
                    Text(isIndependent ? (isFollowingMain ? L10n.t("主屏未指定壁纸，保持系统桌面") : L10n.t("未指定壁纸，将保持系统桌面")) : L10n.t("未设置"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 10)

            VStack(alignment: .trailing, spacing: 8) {
                if isIndependent {
                    if canFollowMain {
                        Button {
                            appState.setFollowMain(!isFollowingMain, displayID: display.id)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: isFollowingMain ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 11, weight: .semibold))
                                Text(L10n.t("跟随主显示器"))
                                    .font(.system(size: 11.5))
                            }
                            .foregroundStyle(isFollowingMain ? Color.teal : Color.secondary)
                        }
                        .buttonStyle(.plain)
                        .help(isFollowingMain ? L10n.t("取消跟随，改为单独指定壁纸") : L10n.t("跟随主显示器当前显示的壁纸"))
                    }
                    WallpaperPickerMenu(
                        title: display.name,
                        selectedID: assignedWallpaper?.id,
                        showsThumbnail: appState.displays.count == 1
                    ) { id in
                        appState.setDisplayWallpaper(id, displayID: display.id)
                    }
                    .opacity(isFollowingMain ? 0.75 : 1)
                    .help(isFollowingMain ? L10n.t("选择壁纸会自动取消「跟随主显示器」") : "")
                    if appState.perScreenAssignments[display.id] != nil && !isFollowingMain {
                        HStack(spacing: 8) {
                            perDisplayRotationMenu
                            Button(L10n.t("清除")) {
                                appState.clearDisplayAssignment(display.id)
                            }
                            .buttonStyle(.link)
                            .font(.system(size: 11))
                        }
                    }
                } else {
                    WallpaperPickerMenu(
                        title: display.name, selectedID: assignedWallpaper?.id,
                        clearTitle: appState.rotationEnabled ? L10n.t("恢复系统桌面并停止轮换") : L10n.t("恢复系统桌面"),
                        showsThumbnail: appState.displays.count == 1
                    ) { id in
                        if let item = appState.wallpaper(id: id) { appState.apply(item) }
                        else { appState.clearGlobalWallpaper() }
                    }
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isFocused ? Color.accentColor.opacity(0.08) : Color.primary.opacity(0.035))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    isDropTargeted ? Color.accentColor : (isFocused ? Color.accentColor.opacity(0.5) : Color.clear),
                    lineWidth: isDropTargeted ? 2 : 1
                )
        )
        .contentShape(Rectangle())
        .accessibilityAction(named: Text(L10n.t("设为此显示器目标"))) {
            appState.focusedDisplayID = display.id
        }
        .onDrop(of: [UTType.utf8PlainText.identifier], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers)
        }
        .onTapGesture {
            if isIndependent { appState.focusedDisplayID = display.id }
        }
    }

    /// 独立显示器模式下，为这块屏幕单独指定轮换范围（默认跟随全局轮换范围）。
    private var perDisplayRotationMenu: some View {
        let selectedID = appState.perDisplayRotationPlaylist[display.id]
        let selectedName = selectedID.flatMap { id in appState.playlists.first { $0.id == id }?.name }
        return Menu {
            Button {
                appState.setPerDisplayRotationPlaylist(nil, displayID: display.id)
            } label: {
                if selectedID == nil {
                    Label(L10n.t("跟随全局范围"), systemImage: "checkmark")
                } else {
                    Text(L10n.t("跟随全局范围"))
                }
            }
            if !appState.playlists.isEmpty {
                Divider()
                ForEach(appState.playlists) { playlist in
                    Button {
                        appState.setPerDisplayRotationPlaylist(playlist.id, displayID: display.id)
                    } label: {
                        if selectedID == playlist.id {
                            Label("\(playlist.name)（\(playlist.wallpaperIDs.count)）", systemImage: "checkmark")
                        } else {
                            Text("\(playlist.name)（\(playlist.wallpaperIDs.count)）")
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 9))
                Text(selectedName ?? L10n.t("轮换范围"))
                    .font(.system(size: 11))
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 7, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(.secondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(L10n.t("这块屏幕自动轮换时使用的播放列表范围"))
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        var accepted = false
        for provider in providers {
            provider.loadObject(ofClass: NSString.self) { object, _ in
                guard let string = object as? String, let id = UUID(uuidString: string) else { return }
                Task { @MainActor in
                    guard let item = appState.wallpaper(id: id) else { return }
                    appState.assignForCurrentMode(item, displayID: display.id)
                }
            }
            accepted = true
        }
        return accepted
    }
}


// MARK: - 自动轮换状态（独立子视图，只让这一行每秒刷新）

private struct RotationStatusRow: View {
    @EnvironmentObject private var appState: AppState
    @State private var now = Date()
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        SettingToggleRow(
            title: L10n.t("开启自动轮换"),
            subtitle: statusText,
            isOn: Binding(
                get: { appState.rotationEnabled },
                set: { appState.setRotationEnabled($0) }
            )
        )
        .onReceive(timer) { date in
            if appState.rotationEnabled { now = date }
        }
    }

    private var statusText: String {
        guard appState.rotationEnabled else {
            return L10n.t("未开启，开启后将按下面的间隔自动更换")
        }
        if appState.collageEnabled { return L10n.t("拼贴开启期间暂停自动轮换") }
        if appState.isFixedSlot(at: now) { return L10n.t("当前时段使用固定壁纸，时段结束后继续轮换") }
        if let last = appState.lastRotationDate {
            let remaining = max(0, Double(appState.rotationInterval.rawValue) - max(0, now.timeIntervalSince(last)))
            let minutes = Int(remaining / 60)
            let seconds = Int(remaining) % 60
            return L10n.t("已开启 · 距离下次切换约 %@ 分 %@ 秒", String(minutes), String(seconds))
        }
        return L10n.t("已开启")
    }
}
