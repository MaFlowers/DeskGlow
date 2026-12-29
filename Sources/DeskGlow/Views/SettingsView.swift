import SwiftUI
import AppKit

struct SettingsView: View {
    @EnvironmentObject private var appState: AppState
    @State private var showResetConfirm = false
    @State private var showAddAppRule = false
    @State private var showSaveScene = false
    @State private var newSceneName = ""
    @State private var showIgnoreApps = false
    @State private var ignoredAppNames: [String: String] = [:]
    @State private var showAddTask = false
    @State private var newTaskHour = 9
    @State private var newTaskMinute = 0
    @State private var newTaskWallpaperID: UUID?
    @State private var newTaskPlaylistID: UUID?

    @State private var sectionQuery = ""
    @State private var showHealthCheck = false
    @State private var showLoginScreenGuide = false
    @State private var showImportConfirm = false
    @State private var pendingImportURL: URL?
    @State private var showBackups = false
    @State private var isCleaningThumbnailCache = false
    @State private var storage: (library: Int64, thumbnails: Int64, stills: Int64)?

    @AppStorage("settings.category") private var category: Category = .general

    private enum Category: String, CaseIterable, Identifiable {
        case general, appearance, video, automation, library
        var id: String { rawValue }

        var title: String {
            switch self {
            case .general: return L10n.t("settings.general")
            case .appearance: return L10n.t("外观与互动")
            case .video: return L10n.t("视频与拼贴")
            case .automation: return L10n.t("自动化")
            case .library: return L10n.t("壁纸库与数据")
            }
        }

        var icon: String {
            switch self {
            case .general: return "gearshape"
            case .appearance: return "paintpalette"
            case .video: return "play.rectangle"
            case .automation: return "clock.arrow.2.circlepath"
            case .library: return "externaldrive"
            }
        }
    }

    private struct SettingsSectionEntry: Identifiable {
        let id: String
        let group: Category
        let title: String
        let keywords: String
    }

    private var sectionEntries: [SettingsSectionEntry] {
        [
            .init(id: "general", group: .general, title: L10n.t("settings.general"), keywords: L10n.t("开机 启动 菜单栏 程序坞 通用 保留 壁纸") + " 界面 语言 登录项 引导 开机自启 language interface login startup onboarding"),
            .init(id: "hotkeys", group: .general, title: L10n.t("settings.hotkeys"), keywords: L10n.t("快捷键 热键") + " 键盘 按键 keyboard shortcuts"),
            .init(id: "about", group: .general, title: L10n.t("settings.about"), keywords: L10n.t("关于 版本") + " 说明 反馈 帮助 help feedback"),
            .init(id: "appearance", group: .appearance, title: L10n.t("settings.appearance"), keywords: L10n.t("填充 焦点 菜单栏 名称 锁屏 登录 登录界面 外观 深色 浅色") + " 锁屏壁纸 适应 拉伸 裁切 缩略图 深浅色 lock screen thumbnail light dark"),
            .init(id: "adjustment", group: .appearance, title: L10n.t("图像调节"), keywords: L10n.t("亮度 对比度 饱和度 色温 模糊 色彩 调色") + " brightness contrast saturation temperature blur"),
            .init(id: "interaction", group: .appearance, title: L10n.t("settings.interaction"), keywords: L10n.t("视差 光晕 鼠标")),
            .init(id: "playback", group: .video, title: L10n.t("settings.playback"), keywords: L10n.t("动态 视频 播放 速度 音量 循环 拼贴 淡入淡出 叠化 crossfade loop") + " HDR SDR 封面 帧 倍速 音频 声音 音量 变速 画质 调暗 夜间 sound audio volume preview dim night"),
            .init(id: "collage", group: .video, title: L10n.t("2×2 拼贴壁纸"), keywords: "拼贴 壁纸 组合 网格 2x2 4张 collage grid tiles"),
            .init(id: "scene", group: .automation, title: L10n.t("场景"), keywords: L10n.t("场景 配置 一键切换")),
            .init(id: "rules", group: .automation, title: L10n.t("settings.appRules"), keywords: L10n.t("应用 规则 前台 全屏 忽略") + " 应用切换 按应用 bundle foreground automatic app full screen"),
            .init(id: "tasks", group: .automation, title: L10n.t("settings.tasks"), keywords: L10n.t("定时 任务 时间") + " 壁纸 日程 schedule time wallpaper"),
            .init(id: "subscriptions", group: .library, title: L10n.t("settings.subscriptions"), keywords: L10n.t("文件夹 订阅 同步") + " 订阅目录 添加文件夹 folder sync import"),
            .init(id: "data", group: .library, title: L10n.t("settings.data"), keywords: L10n.t("数据 存储 缓存 回收 容量 孤立 自动清理 清空 统计 备份 导出 导入 健康检查 恢复") + " 修复 空间 迁移 重置 导入配置 统计数据 library restore backup reset cache")
        ]
    }

    @ViewBuilder
    private func content(for entry: SettingsSectionEntry) -> some View {
        switch entry.id {
        case "general": generalSection
        case "scene": sceneSection
        case "rules": appRuleSection
        case "playback": playbackSection
        case "collage": collageSection
        case "appearance": appearanceSection
        case "adjustment": adjustmentSection
        case "tasks": taskSection
        case "subscriptions": subscriptionSection
        case "interaction": interactionSection
        case "hotkeys": hotKeySection
        case "data": dataSection
        case "about": aboutSection
        default: EmptyView()
        }
    }

    private var searchWords: [String] {
        sectionQuery.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
    }

    private var filteredSections: [SettingsSectionEntry] {
        let words = searchWords
        if words.isEmpty { return sectionEntries.filter { $0.group == category } }
        return sectionEntries.filter { entry in
            let text = [entry.title, entry.keywords, entry.group.title].joined(separator: " ").lowercased()
            return words.allSatisfy { text.contains($0) || text.replacingOccurrences(of: " ", with: "").contains($0) }
        }
    }

    private var categories: some View {
        HStack(spacing: 3) {
            ForEach(Category.allCases) { value in
                let selected = category == value
                Button { category = value } label: {
                    HStack(spacing: 6) {
                        Image(systemName: value.icon).font(.system(size: 12, weight: .medium))
                        Text(value.title).lineLimit(1).font(.system(size: 12.5, weight: .semibold))
                    }
                    .foregroundStyle(selected ? DG.indigo : .secondary)
                    .frame(maxWidth: .infinity, minHeight: 32)
                    .background(selected ? DG.indigo.opacity(0.125) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 11))
    }

    var body: some View {
        let sections = filteredSections
        return VStack(spacing: 0) {
            PageHeader(title: L10n.t("sidebar.settings"), subtitle: L10n.t("系统集成、互动效果与数据管理")) {
                InlineSearchField(text: $sectionQuery, prompt: L10n.t("搜索全部设置"))
                    .frame(minWidth: 192, idealWidth: 242, maxWidth: 275)
            }
            Divider().opacity(0.6)
            Group {
                if searchWords.isEmpty { categories }
                else {
                    HStack {
                        Text(L10n.t("找到 %@ 个设置分区", String(sections.count))).foregroundStyle(.secondary)
                        Spacer()
                        Button(L10n.t("清除搜索")) { sectionQuery.removeAll() }.buttonStyle(.link)
                    }
                    .font(.system(size: 12.5)).frame(height: 38)
                }
            }
            .padding(.horizontal, 24).padding(.top, 14).padding(.bottom, 10)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if sections.isEmpty {
                        EmptyStateView(symbol: "magnifyingglass", title: L10n.t("没有匹配的设置项"),
                                       message: L10n.t("换个关键词试试，或者清空搜索。"),
                                       actionTitle: L10n.t("清除搜索"), action: { sectionQuery = "" })
                            .frame(minHeight: 250)
                    } else {
                        ForEach(sections) { entry in content(for: entry) }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 4)
                .padding(.bottom, 36)
            }
            .id(category.rawValue + "|" + sections.map(\.id).joined(separator: ","))
        }
        .background(WindowBackground())
        .alert(L10n.t("清空所有数据？"), isPresented: $showResetConfirm) {
            Button(L10n.t("取消"), role: .cancel) {}
            Button(L10n.t("清空"), role: .destructive) {
                appState.resetAllData()
            }
        } message: {
            Text(L10n.t("这会删除壁纸库中已导入的所有壁纸、播放列表和全部设置，操作无法撤销。"))
        }
    }

    // MARK: - 通用

    private var generalSection: some View {
        PanelCard(title: L10n.t("settings.general"), systemImage: "gearshape") {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.t("settings.language"))
                        .font(.system(size: 13))
                    Text(L10n.t("settings.language.subtitle"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 12)
                Picker(L10n.t("界面语言"), selection: Binding(
                    get: { AppLanguage(rawValue: appState.appLanguage) ?? .system },
                    set: { newLanguage in
                        let needsRestart = appState.setAppLanguage(newLanguage)
                        if needsRestart {
                            appState.scheduleToast(L10n.t("settings.language.changedRestart", newLanguage.label))
                        } else {
                            appState.scheduleToast(L10n.t("settings.language.changed", newLanguage.label))
                        }
                    }
                )) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.label).tag(language)
                    }
                }
                .labelsHidden()
                .accessibilityLabel(Text(L10n.t("界面语言")))
                .frame(width: 140)
            }
            Divider().opacity(0.5)
            SettingToggleRow(
                title: L10n.t("开机自动启动"),
                subtitle: L10n.t("登录 macOS 后自动运行 DeskGlow 并恢复上次的壁纸"),
                isOn: Binding(
                    get: { appState.launchAtLogin },
                    set: { appState.setLaunchAtLogin($0) }
                )
            )
            Divider().opacity(0.5)
            SettingToggleRow(
                title: L10n.t("在菜单栏显示图标"),
                subtitle: L10n.t("在屏幕顶部菜单栏常驻图标，点击可快速切换和暂停壁纸"),
                isOn: Binding(
                    get: { appState.showInMenuBar },
                    set: { appState.setShowInMenuBar($0) }
                )
            )
            Divider().opacity(0.5)
            SettingToggleRow(
                title: L10n.t("在程序坞显示图标"),
                subtitle: L10n.t("关闭后 DeskGlow 只作为菜单栏应用运行，不占用程序坞位置"),
                isOn: Binding(
                    get: { appState.showDockIcon },
                    set: { appState.setShowDockIcon($0) }
                )
            )
            Divider().opacity(0.5)
            SettingToggleRow(
                title: L10n.t("退出后保留桌面壁纸"),
                subtitle: L10n.t("settings.keepWallpaper.description"),
                isOn: Binding(
                    get: { appState.keepWallpaperOnQuit },
                    set: { appState.setKeepWallpaperOnQuit($0) }
                )
            )
            Divider().opacity(0.5)
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.t("新手引导"))
                        .font(.system(size: 13))
                    Text(L10n.t("重新查看 3 步快速上手：导入、设为壁纸、个性化设置"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 12)
                Button(L10n.t("重新查看")) {
                    appState.replayOnboarding()
                }
                .controlSize(.small)
            }
            if appState.appLanguage != "system" {
                HStack(spacing: 8) {
                    Text(L10n.t("settings.language.restartHint"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button(L10n.t("settings.language.restart")) {
                        relaunchApp()
                    }
                    .controlSize(.small)
                }
            }
            if !appState.showInMenuBar && !appState.showDockIcon {
                Label(L10n.t("菜单栏和程序坞图标都已关闭。按 ⌘Q 退出 DeskGlow 前，请重新打开其中一个入口。"), systemImage: "exclamationmark.triangle")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - 场景

    private var sceneSection: some View {
        PanelCard(
            title: L10n.t("场景"),
            systemImage: "square.stack.3d.up",
            subtitle: L10n.t("把当前壁纸、显示模式、每屏分配与自动轮换设置保存为一套配置，随时一键切换。")
        ) {
            if appState.scenes.isEmpty {
                Text(L10n.t("还没有场景。点击「保存当前配置」，给现在的桌面搭配起个名字。"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 8) {
                    ForEach(appState.scenes) { scene in
                        sceneRow(scene)
                    }
                }
            }
            HStack {
                Button {
                    newSceneName = ""
                    showSaveScene = true
                } label: {
                    Label(L10n.t("保存当前配置"), systemImage: "plus")
                }
                .controlSize(.small)
                Spacer()
                if let active = appState.scenes.first(where: { $0.id == appState.currentSceneID }) {
                    Text(L10n.t("当前场景：%@", String(active.name)))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .alert(L10n.t("保存场景"), isPresented: $showSaveScene) {
            TextField(L10n.t("场景名称（如「工作」「夜间」）"), text: $newSceneName)
            Button(L10n.t("取消"), role: .cancel) {}
            Button(L10n.t("保存")) {
                appState.saveScene(named: newSceneName)
            }
        } message: {
            Text(L10n.t("会保存当前壁纸、显示模式、每屏分配、跟随主屏与自动轮换设置。"))
        }
    }

    private func sceneRow(_ scene: WallpaperScene) -> some View {
        let isActive = scene.id == appState.currentSceneID
        return HStack(spacing: 10) {
            Image(systemName: "square.stack.3d.up.fill")
                .font(.system(size: 13))
                .foregroundStyle(isActive ? Color.accentColor : Color.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(scene.name)
                    .font(.system(size: 12.5, weight: .medium))
                Text(sceneSummary(scene))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if isActive {
                Text(L10n.t("使用中"))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.12), in: Capsule())
            }
            Button {
                appState.applyScene(scene.id)
            } label: {
                Text(isActive ? L10n.t("重新应用") : L10n.t("切换"))
                    .font(.system(size: 11.5))
            }
            .controlSize(.small)
            Button {
                appState.updateScene(scene.id)
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(L10n.t("用当前配置覆盖场景「%@」", scene.name)))
            .help(L10n.t("用当前配置覆盖这个场景"))
            Button {
                appState.deleteScene(scene.id)
            } label: {
                Image(systemName: "trash")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(L10n.t("删除场景「%@」", scene.name)))
            .help(L10n.t("删除场景"))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(isActive ? Color.accentColor.opacity(0.07) : Color.primary.opacity(0.035))
        )
    }

    private func sceneSummary(_ scene: WallpaperScene) -> String {
        let modeText = scene.displayMode.label
        let current = scene.currentWallpaperID.flatMap { appState.wallpaper(id: $0)?.shortName }
        var parts: [String] = [modeText]
        if scene.displayMode == .custom {
            parts.append(L10n.t("%@ 块屏幕已指定", String(scene.perScreenAssignments.count)))
            if !scene.followMainDisplays.isEmpty {
                parts.append(L10n.t("%@ 块跟随主屏", String(scene.followMainDisplays.count)))
            }
        } else if let current {
            parts.append(current)
        }
        if scene.rotationEnabled {
            parts.append(L10n.t("自动轮换"))
        }
        return parts.joined(separator: " · ")
    }

    // MARK: - 动态壁纸播放


    // MARK: - 图像调节

    private var adjustmentSection: some View {
        PanelCard(title: L10n.t("图像调节"), systemImage: "slider.horizontal.3") {
            Text(L10n.t("对桌面壁纸叠加色彩与柔化效果，支持静态图片与视频；不影响原文件。"))
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            adjustmentSlider(
                title: L10n.t("亮度"),
                value: Binding(
                    get: { appState.adjustment.brightness },
                    set: { v in var a = appState.adjustment; a.brightness = v; appState.setAdjustment(a) }
                ),
                range: -0.3...0.3,
                format: { String(format: "%+.2f", $0) }
            )
            adjustmentSlider(
                title: L10n.t("对比度"),
                value: Binding(
                    get: { appState.adjustment.contrast },
                    set: { v in var a = appState.adjustment; a.contrast = v; appState.setAdjustment(a) }
                ),
                range: 0.5...1.5,
                format: { String(format: "%.2f×", $0) }
            )
            adjustmentSlider(
                title: L10n.t("饱和度"),
                value: Binding(
                    get: { appState.adjustment.saturation },
                    set: { v in var a = appState.adjustment; a.saturation = v; appState.setAdjustment(a) }
                ),
                range: 0...2,
                format: { String(format: "%.2f×", $0) }
            )
            adjustmentSlider(
                title: L10n.t("色温"),
                value: Binding(
                    get: { appState.adjustment.temperature },
                    set: { v in var a = appState.adjustment; a.temperature = v; appState.setAdjustment(a) }
                ),
                range: -50...50,
                format: { v in
                    if abs(v) < 0.5 { return L10n.t("中性") }
                    return v > 0 ? String(format: "%+.0f %@", v, L10n.t("偏暖")) : String(format: "%.0f %@", v, L10n.t("偏冷"))
                }
            )
            adjustmentSlider(
                title: L10n.t("模糊"),
                value: Binding(
                    get: { appState.adjustment.blur },
                    set: { v in var a = appState.adjustment; a.blur = v; appState.setAdjustment(a) }
                ),
                range: 0...24,
                format: { String(format: "%.1f px", $0) }
            )

            Divider().opacity(0.5)
            HStack {
                Button(L10n.t("恢复中性")) {
                    appState.setAdjustment(.neutral)
                }
                .disabled(appState.adjustment.isNeutral)
                Spacer()
            }
        }
    }

    private func adjustmentSlider(
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        format: @escaping (Double) -> String
    ) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.system(size: 12.5))
                .frame(width: 64, alignment: .leading)
            Slider(value: value, in: range)
                .accessibilityLabel(Text(title))
                .accessibilityValue(Text(format(value.wrappedValue)))
            Text(format(value.wrappedValue))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .frame(width: 86, alignment: .trailing)
        }
    }

    private var playbackSection: some View {
        PanelCard(
            title: L10n.t("settings.playback"),
            systemImage: "play.circle",
            subtitle: L10n.t("控制视频壁纸的播放速度，以及用作系统桌面封面帧的时间点。")
        ) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(L10n.t("播放速度"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Picker(L10n.t("播放速度"), selection: Binding(
                        get: { VideoPlaybackRate.closest(appState.playbackRate) },
                        set: { appState.setPlaybackRate($0.rawValue) }
                    )) {
                        ForEach(VideoPlaybackRate.allCases) { rate in
                            Text(rate.label).tag(rate)
                        }
                    }
                    .labelsHidden()
                    .accessibilityLabel(Text(L10n.t("播放速度")))
                    .frame(width: 140)
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text(L10n.t("退出后桌面封面帧"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Picker(L10n.t("退出后桌面封面帧"), selection: Binding(
                        get: { VideoStillFrame.closest(appState.stillFrame) },
                        set: { appState.setStillFrame($0.rawValue) }
                    )) {
                        ForEach(VideoStillFrame.allCases) { frame in
                            Text(frame.label).tag(frame)
                        }
                    }
                    .labelsHidden()
                    .accessibilityLabel(Text(L10n.t("退出后桌面封面帧")))
                    .frame(width: 120)
                }

                Spacer()
            }

            Divider().opacity(0.5)

            SettingToggleRow(
                title: L10n.t("夜间时段调暗壁纸"),
                subtitle: L10n.t("在「按时间段切换」的夜间时段给壁纸叠加一层轻微暗色，减少夜间刺眼"),
                isOn: Binding(
                    get: { appState.nightDimEnabled },
                    set: { appState.setNightDim($0) }
                )
            )

            Divider().opacity(0.5)

            SettingToggleRow(
                title: L10n.t("播放视频原声"),
                subtitle: L10n.t("默认静音；开启后动态壁纸会播放视频自带的声音（桌面场景可能不适合）"),
                isOn: Binding(
                    get: { appState.videoAudioEnabled },
                    set: { appState.setVideoAudio(enabled: $0) }
                )
            )
            if appState.videoAudioEnabled {
                HStack(spacing: 8) {
                    Image(systemName: "speaker.wave.2")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Slider(value: Binding(
                        get: { appState.videoVolume },
                        set: { appState.setVideoAudio(enabled: true, volume: $0) }
                    ), in: 0...1)
                    .frame(width: 180)
                    .accessibilityLabel(Text(L10n.t("视频音量")))
                    .accessibilityValue(Text("\(Int((appState.videoVolume * 100).rounded()))%"))
                    Text("\(Int(appState.videoVolume * 100))%")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .frame(width: 34, alignment: .trailing)
                    Spacer()
                }
            }
            Divider().opacity(0.5)
            HStack(spacing: 14) {
                Text(L10n.t("循环区间"))
                    .font(.system(size: 12.5))
                Picker(L10n.t("循环区间"), selection: Binding(
                    get: { loopRangeLabel },
                    set: { label in applyLoopRangeLabel(label) }
                )) {
                    ForEach([L10n.t("整段循环"), L10n.t("前 5 秒"), L10n.t("前 10 秒"), L10n.t("前 30 秒")], id: \.self) { label in
                        Text(label).tag(label)
                    }
                }
                .labelsHidden()
                .accessibilityLabel(Text(L10n.t("循环区间")))
                .frame(width: 186)
                Spacer()
            }
            Divider().opacity(0.5)
            SettingToggleRow(
                title: L10n.t("循环淡入淡出"),
                subtitle: L10n.t("在循环点将结尾与下一段开头平滑叠化，避免画面硬跳"),
                isOn: Binding(
                    get: { appState.videoLoopTransitionEnabled },
                    set: { appState.setVideoLoopTransition(enabled: $0) }
                )
            )
            if appState.videoLoopTransitionEnabled {
                HStack(spacing: 10) {
                    Text(L10n.t("叠化时长"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Slider(
                        value: Binding(
                            get: { appState.videoLoopTransitionDuration },
                            set: { appState.setVideoLoopTransition(enabled: true, duration: $0) }
                        ),
                        in: VideoLoopTransitionPlan.allowedRange
                    )
                    .frame(width: 160)
                    .accessibilityLabel(Text(L10n.t("叠化时长")))
                    .accessibilityValue(Text(String(format: "%.1f s", appState.videoLoopTransitionDuration)))
                    Text(String(format: "%.1f s", appState.videoLoopTransitionDuration))
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 44, alignment: .trailing)
                    Spacer()
                }
            }
            Divider().opacity(0.5)
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.t("动态范围（HDR）"))
                        .font(.system(size: 12.5))
                    Text(L10n.t("仅在屏幕支持且内容带 HDR 信息时启用高动态范围"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Picker(L10n.t("动态范围（HDR）"), selection: Binding(
                    get: { appState.dynamicRangePreference },
                    set: { appState.setDynamicRangePreference($0) }
                )) {
                    ForEach(DynamicRangePreference.allCases) { pref in
                        Text(pref.label).tag(pref)
                    }
                }
                .labelsHidden()
                .accessibilityLabel(Text(L10n.t("动态范围（HDR）")))
                .frame(width: 200)
            }
            Divider().opacity(0.5)
            SettingToggleRow(
                title: L10n.t("视频播放列表轮播"),
                subtitle: L10n.t("把播放列表里的视频壁纸依次播放（未指定列表时使用全部视频）"),
                isOn: Binding(
                    get: { appState.videoPlaylistEnabled },
                    set: { appState.setVideoPlaylistEnabled($0) }
                )
            )
            if appState.videoPlaylistEnabled {
                HStack(spacing: 8) {
                    Text(L10n.t("播放列表"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Menu {
                        Button {
                            appState.setVideoPlaylist(nil)
                        } label: {
                            Label(L10n.t("全部视频"), systemImage: appState.videoPlaylistID == nil ? "checkmark" : "film")
                        }
                        if !appState.playlists.isEmpty {
                            Divider()
                            ForEach(appState.playlists) { playlist in
                                Button {
                                    appState.setVideoPlaylist(playlist.id)
                                } label: {
                                    Label("\(playlist.name)（\(playlist.wallpaperIDs.count)）",
                                          systemImage: appState.videoPlaylistID == playlist.id ? "checkmark" : "film")
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(appState.videoPlaylistID.flatMap { id in appState.playlists.first { $0.id == id }?.name } ?? L10n.t("全部视频"))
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
                    .accessibilityLabel(Text(L10n.t("播放列表")))
                    .accessibilityValue(Text(appState.videoPlaylistID.flatMap { id in appState.playlists.first { $0.id == id }?.name } ?? L10n.t("全部视频")))
                    Spacer()
                }
            }
        }
    }

    private var loopRangeLabel: String {
        guard let end = appState.videoLoopEnd, end > 0 else { return L10n.t("整段循环") }
        return L10n.t("前 %@ 秒", String(Int(end)))
    }

    private func applyLoopRangeLabel(_ label: String) {
        switch label {
        case L10n.t("前 5 秒"): appState.setVideoLoop(start: 0, end: 5)
        case L10n.t("前 10 秒"): appState.setVideoLoop(start: 0, end: 10)
        case L10n.t("前 30 秒"): appState.setVideoLoop(start: 0, end: 30)
        default: appState.setVideoLoop(start: nil, end: nil)
        }
    }

    // MARK: - 壁纸显示

    private var appearanceSection: some View {
        PanelCard(
            title: L10n.t("settings.appearance"),
            systemImage: "rectangle.inset.filled",
            subtitle: L10n.t("壁纸在屏幕上的填充方式，以及菜单栏图标是否显示当前壁纸名称。")
        ) {
            HStack(spacing: 14) {
                Text(L10n.t("填充方式"))
                    .font(.system(size: 12.5))
                Picker(L10n.t("填充方式"), selection: Binding(
                    get: { appState.fillMode },
                    set: { appState.setFillMode($0) }
                )) {
                    ForEach(WallpaperFillMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .labelsHidden()
                .accessibilityLabel(Text(L10n.t("填充方式")))
                .frame(width: 160)
                Spacer()
            }
            if appState.fillMode == .fill {
                HStack(spacing: 14) {
                    Text(L10n.t("画面焦点"))
                        .font(.system(size: 12.5))
                    Picker(L10n.t("画面焦点"), selection: Binding(
                        get: { appState.fillFocus },
                        set: { appState.setFillFocus($0) }
                    )) {
                        ForEach(FillFocus.allCases) { focus in
                            Text(focus.label).tag(focus)
                        }
                    }
                    .labelsHidden()
                    .accessibilityLabel(Text(L10n.t("画面焦点")))
                    .frame(width: 160)
                    Spacer()
                }
            }
            Divider().opacity(0.5)
            SettingToggleRow(
                title: L10n.t("菜单栏显示当前壁纸缩略图"),
                subtitle: L10n.t("把菜单栏图标换成当前壁纸的小缩略图"),
                isOn: Binding(
                    get: { appState.menuBarShowThumbnail },
                    set: { appState.setMenuBarShowThumbnail($0) }
                )
            )
            Divider().opacity(0.5)
            SettingToggleRow(
                title: L10n.t("菜单栏显示当前壁纸名称"),
                subtitle: L10n.t("在菜单栏图标旁显示当前壁纸名称（过长会截断）"),
                isOn: Binding(
                    get: { appState.menuBarShowName },
                    set: { appState.setMenuBarShowName($0) }
                )
            )
            Divider().opacity(0.5)
            HStack(spacing: 28) {
                VStack(alignment: .leading, spacing: 6) {
                    Label(L10n.t("浅色外观壁纸"), systemImage: "sun.max")
                    WallpaperPickerMenu(title: L10n.t("浅色外观壁纸"), selectedID: appState.appearanceWallpaper.lightID,
                                        emptyTitle: L10n.t("不使用")) { id in
                        appState.setAppearanceWallpaper(light: id, dark: appState.appearanceWallpaper.darkID)
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Label(L10n.t("深色外观壁纸"), systemImage: "moon")
                    WallpaperPickerMenu(title: L10n.t("深色外观壁纸"), selectedID: appState.appearanceWallpaper.darkID,
                                        emptyTitle: L10n.t("不使用")) { id in
                        appState.setAppearanceWallpaper(light: appState.appearanceWallpaper.lightID, dark: id)
                    }
                }
                Spacer()
            }
            .font(.system(size: 12.5))
            Divider().opacity(0.5)
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.t("锁屏时显示指定壁纸"))
                        .font(.system(size: 13))
                    Text(L10n.t("检测到锁屏时，把系统桌面临时换成这张静态图；解锁后恢复。动态壁纸会使用其封面帧。"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 10)
                WallpaperPickerMenu(title: L10n.t("锁屏时显示指定壁纸"), selectedID: appState.lockWallpaperID,
                                    emptyTitle: L10n.t("不使用")) { id in
                    appState.setLockWallpaper(id)
                }
            }
            Divider().opacity(0.5)
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.t("登录界面与锁屏壁纸"))
                        .font(.system(size: 13))
                    Text(L10n.t("仅使用公开接口：同步系统桌面联动锁屏、导出静态封面帧或打开系统墙纸设置"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 10)
                Button {
                    showLoginScreenGuide = true
                } label: {
                    Label(L10n.t("查看方案…"), systemImage: "lock.display")
                }
                .controlSize(.small)
            }
            .sheet(isPresented: $showLoginScreenGuide) {
                LoginScreenGuideSheet()
                    .environmentObject(appState)
            }
        }
    }

    private var collageSection: some View {
        PanelCard(title: L10n.t("2×2 拼贴壁纸"), systemImage: "square.grid.2x2") {
            SettingToggleRow(
                title: L10n.t("启用拼贴"),
                subtitle: L10n.t("把最多 4 张壁纸拼成 2×2 网格铺满屏幕（与填充方式互不影响）"),
                isOn: Binding(
                    get: { appState.collageEnabled },
                    set: { appState.setCollage(enabled: $0) }
                )
            )
            .disabled(appState.wallpapers.isEmpty)
            if appState.collageEnabled {
                let ids = appState.collageWallpaperIDs
                Text(L10n.t("已选 %@ 张（按顺序取前 4 张，不足时循环）", String(ids.count)))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 144, maximum: 218), spacing: 8)], alignment: .leading, spacing: 8) {
                    ForEach(0..<min(4, ids.count + 1), id: \.self) { slot in
                        WallpaperPickerMenu(
                            title: L10n.t("拼贴位置 %@", String(slot + 1)),
                            selectedID: slot < ids.count ? ids[slot] : nil,
                            clearTitle: ids.count == 1 ? L10n.t("关闭拼贴") : L10n.t("移除"),
                            omittedIDs: Set(ids), width: nil
                        ) { chosen in
                            appState.setCollageItem(chosen, at: slot)
                        }
                    }
                }
            }
        }
    }

    // MARK: - 定时任务

    private var taskSection: some View {
        PanelCard(
            title: L10n.t("settings.tasks"),
            systemImage: "clock.badge.checkmark",
            subtitle: L10n.t("每天固定时刻切换到指定壁纸或播放列表（可设置多个）。")
        ) {
            if appState.scheduledTasks.isEmpty {
                Text(L10n.t("还没有定时任务。点击「添加任务」，选择时间与目标。"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 8) {
                    ForEach(appState.scheduledTasks) { task in
                        taskRow(task)
                    }
                }
            }
            HStack {
                Button {
                    newTaskHour = 9
                    newTaskMinute = 0
                    newTaskWallpaperID = appState.wallpapers.first?.id
                    newTaskPlaylistID = nil
                    showAddTask = true
                } label: {
                    Label(L10n.t("添加任务"), systemImage: "plus")
                }
                .controlSize(.small)
                .disabled(appState.wallpapers.isEmpty)
                Spacer()
            }
        }
        .sheet(isPresented: $showAddTask) {
            AddScheduledTaskSheet(
                hour: $newTaskHour,
                minute: $newTaskMinute,
                wallpaperID: $newTaskWallpaperID,
                playlistID: $newTaskPlaylistID
            ) {
                appState.addScheduledTask(
                    hour: newTaskHour,
                    minute: newTaskMinute,
                    wallpaperID: newTaskPlaylistID == nil ? newTaskWallpaperID : nil,
                    playlistID: newTaskPlaylistID
                )
            }
            .environmentObject(appState)
        }
    }

    private func taskTargetLabel(_ task: ScheduledTask) -> String {
        if let pid = task.playlistID, let playlist = appState.playlists.first(where: { $0.id == pid }) {
            return playlist.name
        }
        if let wid = task.wallpaperID, let item = appState.wallpaper(id: wid) {
            return item.shortName
        }
        return L10n.t("目标已被移除")
    }

    private func taskRow(_ task: ScheduledTask) -> some View {
        HStack(spacing: 10) {
            Text(task.timeText)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .frame(width: 52, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                if let id = task.playlistID, let playlist = appState.playlists.first(where: { $0.id == id }) {
                    Text(L10n.t("播放列表：%@", String(playlist.name)))
                        .font(.system(size: 12.5, weight: .medium))
                        .lineLimit(1)
                } else if let id = task.wallpaperID, let item = appState.wallpaper(id: id) {
                    Text(item.shortName)
                        .font(.system(size: 12.5, weight: .medium))
                        .lineLimit(1)
                } else {
                    Text(L10n.t("目标已被移除"))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.orange)
                }
                Text(L10n.t("距离下次触发约 %@", String(nextTriggerText(task))))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: Binding(
                get: { task.isEnabled },
                set: { appState.setScheduledTaskEnabled(task.id, enabled: $0) }
            ))
            .labelsHidden()
            .accessibilityLabel(Text(L10n.t("启用定时任务 %@（%@）", task.timeText, taskTargetLabel(task))))
            .toggleStyle(.switch)
            .controlSize(.small)
            Button {
                appState.removeScheduledTask(task.id)
            } label: {
                Image(systemName: "trash")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(L10n.t("删除 %@ 的定时任务", task.timeText)))
            .help(L10n.t("删除任务"))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func nextTriggerText(_ task: ScheduledTask) -> String {
        let seconds = Int(task.secondsUntilNext())
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        if hours > 0 { return L10n.t("%@ 小时 %@ 分", String(hours), String(minutes)) }
        return L10n.t("%@ 分钟", String(minutes))
    }

    // MARK: - 文件夹订阅

    private var subscriptionSection: some View {
        PanelCard(
            title: L10n.t("settings.subscriptions"),
            systemImage: "folder.badge.gearshape",
            subtitle: L10n.t("订阅一个外部文件夹：里面的图片/视频变化时会自动同步进壁纸库。")
        ) {
            if appState.folderSubscriptions.isEmpty {
                Text(L10n.t("还没有订阅的文件夹。点击「添加文件夹」，选择如「图片/壁纸」之类的目录。"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 8) {
                    ForEach(appState.folderSubscriptions) { sub in
                        HStack(spacing: 10) {
                            Image(systemName: "folder")
                                .foregroundStyle(Color.accentColor)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(sub.name)
                                    .font(.system(size: 12.5, weight: .medium))
                                Text(sub.path)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer(minLength: 8)
                            Toggle("", isOn: Binding(
                                get: { sub.isEnabled },
                                set: { appState.setFolderSubscriptionEnabled(sub.id, enabled: $0) }
                            ))
                            .labelsHidden()
                            .accessibilityLabel(Text(L10n.t("启用文件夹订阅：%@", sub.name)))
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            Button {
                                appState.removeFolderSubscription(sub.id)
                            } label: {
                                Image(systemName: "trash")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text(L10n.t("取消订阅「%@」", sub.name)))
                            .help(L10n.t("取消订阅"))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                }
            }
            HStack(spacing: 8) {
                Button {
                    chooseSubscriptionFolder()
                } label: {
                    Label(L10n.t("添加文件夹"), systemImage: "plus")
                }
                .controlSize(.small)
                Button {
                    appState.syncFolderSubscriptions(force: true)
                } label: {
                    Label(L10n.t("立即同步"), systemImage: "arrow.clockwise")
                }
                .controlSize(.small)
                .disabled(appState.folderSubscriptions.isEmpty)
                Spacer()
            }
        }
    }

    /// 重启应用（用于让语言等设置完全生效）。
    private func relaunchApp() {
        let url = Bundle.main.bundleURL
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, _ in
            DispatchQueue.main.async {
                NSApp.terminate(nil)
            }
        }
    }

    private func chooseSubscriptionFolder() {
        let panel = NSOpenPanel()
        panel.title = L10n.t("订阅文件夹")
        panel.message = L10n.t("选择包含壁纸的文件夹（会订阅该文件夹，变化时自动同步）")
        panel.prompt = L10n.t("订阅")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            appState.addFolderSubscription(url)
        }
    }

    // MARK: - 互动

    private var interactionSection: some View {
        PanelCard(
            title: L10n.t("settings.interaction"),
            systemImage: "cursorarrow.motionlines",
            subtitle: L10n.t("仅作用于静态图片壁纸，鼠标移动时壁纸产生轻微反馈。")
        ) {
            SettingToggleRow(
                title: L10n.t("鼠标视差"),
                subtitle: L10n.t("壁纸随鼠标移动轻微平移，带来空间层次感"),
                isOn: Binding(
                    get: { appState.parallaxEnabled },
                    set: { appState.setParallax($0) }
                )
            )
            HStack(spacing: 8) {
                Text(L10n.t("视差强度"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Picker(L10n.t("视差强度"), selection: Binding(
                    get: { appState.parallaxStrength },
                    set: { appState.setParallaxStrength($0) }
                )) {
                    ForEach(ParallaxStrength.allCases) { strength in
                        Text(strength.label).tag(strength)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityLabel(Text(L10n.t("视差强度")))
                .frame(width: 200)
                Spacer()
            }
            .opacity(appState.parallaxEnabled ? 1 : 0.5)
            .disabled(!appState.parallaxEnabled)

            Divider().opacity(0.5)
            SettingToggleRow(
                title: L10n.t("鼠标光晕"),
                subtitle: L10n.t("在鼠标附近叠加柔和的高光"),
                isOn: Binding(
                    get: { appState.glowEnabled },
                    set: { appState.setGlow($0) }
                )
            )
            HStack(spacing: 8) {
                Text(L10n.t("光晕强度"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Picker(L10n.t("光晕强度"), selection: Binding(
                    get: { appState.glowStrength },
                    set: { appState.setGlowStrength($0) }
                )) {
                    ForEach(GlowStrength.allCases) { strength in
                        Text(strength.label).tag(strength)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityLabel(Text(L10n.t("光晕强度")))
                .frame(width: 200)
                Spacer()
            }
            .opacity(appState.glowEnabled ? 1 : 0.5)
            .disabled(!appState.glowEnabled)
        }
    }

    // MARK: - 快捷键

    private var hotKeySection: some View {
        PanelCard(
            title: L10n.t("settings.hotkeys"),
            systemImage: "command",
            subtitle: L10n.t("开启后可在任何应用中触发（Carbon 热键，无需辅助功能权限）。点击键帽可录制新的组合键。")
        ) {
            SettingToggleRow(
                title: L10n.t("启用全局快捷键"),
                subtitle: L10n.t("开启后生效，与其他应用冲突时可能无效"),
                isOn: Binding(
                    get: { appState.hotKeyEnabled },
                    set: { appState.setHotKeyEnabled($0) }
                )
            )
            VStack(spacing: 8) {
                HotKeyRecorderView(
                    title: L10n.t("立即切换下一张壁纸"),
                    binding: appState.nextHotKey
                ) { binding in
                    appState.setNextHotKey(binding)
                }
                HotKeyRecorderView(
                    title: L10n.t("暂停 / 恢复动态壁纸"),
                    binding: appState.pauseHotKey
                ) { binding in
                    appState.setPauseHotKey(binding)
                }
                HotKeyRecorderView(
                    title: L10n.t("随机换一张壁纸"),
                    binding: appState.randomHotKey
                ) { binding in
                    appState.setRandomHotKey(binding)
                }
                HotKeyRecorderView(
                    title: L10n.t("打开主窗口"),
                    binding: appState.openMainHotKey
                ) { binding in
                    appState.setOpenMainHotKey(binding)
                }
                HotKeyRecorderView(
                    title: L10n.t("回到上一张壁纸"),
                    binding: appState.previousHotKey
                ) { binding in
                    appState.setPreviousHotKey(binding)
                }
            }
            .padding(.top, 2)
            .opacity(appState.hotKeyEnabled ? 1 : 0.5)
            .disabled(!appState.hotKeyEnabled)

            HStack {
                Button(L10n.t("恢复默认快捷键")) {
                    appState.resetHotKeys()
                }
                .controlSize(.small)
                .disabled(!appState.hotKeyEnabled)
                Spacer()
            }

            if appState.hotKeyEnabled && appState.hotKeyConflict {
                Label(L10n.t("有快捷键被其他应用占用，部分功能可能无法触发"), systemImage: "exclamationmark.triangle")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider().opacity(0.5)
            Text(L10n.t("窗口内键盘导航（无需开启全局快捷键）"))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 6) {
                shortcutRow(keys: ["←", "→", "↑", "↓"], title: L10n.t("在壁纸库中移动选中项"))
                shortcutRow(keys: ["Space"], title: L10n.t("预览选中的壁纸"))
                shortcutRow(keys: ["↩"], title: L10n.t("把选中壁纸设为桌面"))
                shortcutRow(keys: ["⌘F"], title: L10n.t("聚焦搜索框"))
                shortcutRow(keys: ["Esc"], title: L10n.t("清空搜索 / 退出多选"))
            }
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: - 按应用自动切换

    private var appRuleSection: some View {
        PanelCard(
            title: L10n.t("settings.appRules"),
            systemImage: "app.badge",
            subtitle: L10n.t("当指定应用在前台时，临时切换到对应壁纸；切换到其他应用后恢复。可指定只作用于某块显示器或仅全屏时生效。")
        ) {
            if appState.appRules.isEmpty {
                Text(L10n.t("还没有规则。点击「添加规则」，选择一个应用和一张壁纸。"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 8) {
                    ForEach(appState.appRules) { rule in
                        appRuleRow(rule)
                    }
                }
            }
            HStack {
                Button {
                    showAddAppRule = true
                } label: {
                    Label(L10n.t("添加规则"), systemImage: "plus")
                }
                .controlSize(.small)
                .disabled(appState.wallpapers.isEmpty)
                Spacer()
                if appState.wallpapers.isEmpty {
                    Text(L10n.t("先导入壁纸后再添加规则"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }

            Divider().opacity(0.5)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(L10n.t("忽略的应用"))
                        .font(.system(size: 12.5, weight: .medium))
                    Spacer()
                    Button {
                        showIgnoreApps = true
                    } label: {
                        Label(L10n.t("选择…"), systemImage: "plus")
                    }
                    .controlSize(.small)
                }
                if appState.ignoredAppBundleIDs.isEmpty {
                    Text(L10n.t("这些应用在前台时不会触发任何规则（例如全屏视频播放器）。"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                } else {
                    FlowChips(items: appState.ignoredAppBundleIDs, names: ignoredAppNames) { id in
                        appState.setIgnoredApps(appState.ignoredAppBundleIDs.filter { $0 != id })
                    }
                    .task(id: appState.ignoredAppBundleIDs) {
                        let ids = Set(appState.ignoredAppBundleIDs)
                        let apps = await AppCatalog.shared.installedApps()
                        guard !Task.isCancelled else { return }
                        var names = Dictionary(uniqueKeysWithValues: apps.filter { ids.contains($0.id) }.map { ($0.id, $0.name) })
                        for rule in appState.appRules where ids.contains(rule.bundleID) && names[rule.bundleID] == nil {
                            names[rule.bundleID] = rule.appName
                        }
                        ignoredAppNames = names
                    }
                }
            }
        }
        .sheet(isPresented: $showAddAppRule) {
            AddAppRuleSheet()
                .environmentObject(appState)
        }
        .sheet(isPresented: $showIgnoreApps) {
            IgnoreAppsSheet()
                .environmentObject(appState)
        }
    }

    private func appRuleRow(_ rule: AppWallpaperRule) -> some View {
        HStack(spacing: 10) {
            Image(nsImage: AppIconProvider.icon(for: rule.bundleID))
                .resizable()
                .frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(rule.appName)
                        .font(.system(size: 12.5, weight: .medium))
                    if rule.onlyWhenFullscreen {
                        Text(L10n.t("仅全屏"))
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Color.orange.opacity(0.14), in: Capsule())
                    }
                    if let range = rule.hourRangeText {
                        Text(range)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.purple)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Color.purple.opacity(0.14), in: Capsule())
                    }
                    if let target = rule.targetDisplayID,
                       let display = appState.displays.first(where: { $0.id == target }) {
                        Text(display.name)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.teal)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Color.teal.opacity(0.14), in: Capsule())
                            .lineLimit(1)
                    }
                }
                if let wallpaper = appState.wallpaper(id: rule.wallpaperID) {
                    Text(L10n.t("显示「%@」", String(wallpaper.shortName)))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Text(L10n.t("壁纸已被移除"))
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                }
            }
            Spacer(minLength: 8)
            Toggle("", isOn: Binding(
                get: { rule.isEnabled },
                set: { appState.setAppRuleEnabled(rule.id, enabled: $0) }
            ))
            .labelsHidden()
            .accessibilityLabel(Text(L10n.t("启用应用规则：%@", rule.appName)))
            .toggleStyle(.switch)
            .controlSize(.small)
            Button {
                appState.removeAppRule(rule.id)
            } label: {
                Image(systemName: "trash")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(L10n.t("删除「%@」的应用规则", rule.appName)))
            .help(L10n.t("删除规则"))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func shortcutRow(keys: [String], title: String) -> some View {
        HStack(spacing: 6) {
            HStack(spacing: 3) {
                ForEach(keys, id: \.self) { key in
                    Text(key)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .frame(minWidth: 24, minHeight: 24)
                        .padding(.horizontal, 3)
                        .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                        )
                }
            }
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - 数据

    private var dataSection: some View {
        PanelCard(title: L10n.t("settings.data"), systemImage: "internaldrive") {
            VStack(alignment: .leading, spacing: 6) {
                infoRow(L10n.t("壁纸库位置"), value: appState.library.libraryURL.path)
                infoRow(L10n.t("壁纸数量"), value: L10n.t("%@ 张（静态 %@ · 动态 %@）", String(appState.wallpapers.count), String(appState.imageCount), String(appState.videoCount)))
                infoRow(L10n.t("已用空间"), value: usedSpaceText)
                infoRow(L10n.t("使用统计"), value: L10n.t("已应用 %@ 次", String(appState.usageStats.values.reduce(0) { $0 + min(Int.max - $0, max(0, $1.count)) })))
                infoRow(L10n.t("当前版本"), value: "DeskGlow \(AppInfo.version)")
            }

            Divider().opacity(0.5)

            HStack(spacing: 10) {
                Button {
                    appState.rescanLibrary()
                } label: {
                    Label(L10n.t("重新扫描壁纸库"), systemImage: "arrow.clockwise")
                }
                .controlSize(.small)

                Button {
                    appState.openLibraryFolderInFinder()
                } label: {
                    Label(L10n.t("在访达中打开"), systemImage: "folder")
                }
                .controlSize(.small)

                Button {
                    clearAllThumbnails()
                } label: {
                    Label(L10n.t("清空缩略图缓存"), systemImage: "trash")
                }
                .controlSize(.small)
                .accessibilityLabel(Text(L10n.t("清空缩略图缓存")))
                .disabled(isCleaningThumbnailCache)

                if !appState.excludedSources.isEmpty {
                    Button(L10n.t("恢复隐藏的引用")) { appState.restoreExcludedSources() }
                        .controlSize(.small)
                }

                Spacer(minLength: 6)

                Button(role: .destructive) {
                    showResetConfirm = true
                } label: {
                    Label(L10n.t("清空所有数据"), systemImage: "trash")
                }
                .controlSize(.small)
                .disabled(appState.isImporting)
            }

            Divider().opacity(0.5)
            cacheMaintenanceBlock
            .task(id: appState.isScanningLibrary) {
                if !appState.isScanningLibrary { await refreshStorage() }
            }

            Divider().opacity(0.5)
            Text(L10n.t("配置备份与壁纸库维护"))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            HStack(spacing: 10) {
                Button {
                    exportConfiguration()
                } label: {
                    Label(L10n.t("导出配置"), systemImage: "square.and.arrow.up")
                }
                .controlSize(.small)

                Button {
                    chooseConfigurationToImport()
                } label: {
                    Label(L10n.t("导入配置"), systemImage: "square.and.arrow.down")
                }
                .controlSize(.small)

                Button {
                    showBackups = true
                } label: {
                    Label(L10n.t("恢复自动备份"), systemImage: "clock.arrow.circlepath")
                }
                .controlSize(.small)

                Button {
                    showHealthCheck = true
                } label: {
                    Label(L10n.t("健康检查"), systemImage: "heart.text.square")
                }
                .controlSize(.small)
                Spacer(minLength: 0)
            }
            Text(L10n.t("每次自动保存前会保留最近 5 份配置备份（间隔 30 分钟）；状态文件损坏时会自动从备份恢复。"))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .sheet(isPresented: $showHealthCheck) {
            LibraryHealthSheet()
                .environmentObject(appState)
        }
        .sheet(isPresented: $showBackups) {
            StateBackupsSheet(
                backups: appState.configurationBackups(),
                onRestore: { url in
                    appState.restoreConfiguration(from: url)
                    showBackups = false
                }
            )
        }
        .alert(L10n.t("导入配置？"), isPresented: $showImportConfirm) {
            Button(L10n.t("取消"), role: .cancel) {}
            Button(L10n.t("导入")) {
                if let url = pendingImportURL {
                    appState.importConfiguration(from: url)
                }
            }
        } message: {
            Text(L10n.t("导入会覆盖当前的壁纸配置、播放列表和设置；导入前的配置会先自动备份，可在「恢复自动备份」中找回。"))
        }
    }

    private func exportConfiguration() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "DeskGlow-Config.json"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        appState.exportConfiguration(to: url)
    }

    private func chooseConfigurationToImport() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        pendingImportURL = url
        showImportConfirm = true
    }

    private var usedSpaceText: String {
        guard let breakdown = storage else { return "…" }
        let total = breakdown.library + breakdown.thumbnails + breakdown.stills
        func text(_ bytes: Int64) -> String {
            ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        }
        return L10n.t("%@（壁纸 %@ · 缩略图 %@ · 封面帧 %@）", String(text(total)), String(text(breakdown.library)), String(text(breakdown.thumbnails)), String(text(breakdown.stills)))
    }

    private func infoRow(_ title: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(width: 128, alignment: .leading)
            Text(value)
                .font(.system(size: 12))
                .textSelection(.enabled)
                .lineLimit(2)
                .truncationMode(.middle)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    @State private var thumbnailCacheSizeText: String = "—"

    private var cacheMaintenanceBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.t("缩略图缓存自动回收"))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)

            infoRow(L10n.t("当前缩略图缓存"), value: thumbnailCacheSizeText)

            SettingToggleRow(
                title: L10n.t("自动回收缩略图缓存"),
                subtitle: L10n.t("壁纸库更新后自动清理过期与超容量的缓存文件"),
                isOn: Binding(
                    get: { appState.thumbnailCacheAutoCleanEnabled },
                    set: { appState.setThumbnailCacheAutoClean(enabled: $0) }
                )
            )

            HStack(spacing: 10) {
                Text(L10n.t("缓存容量上限"))
                    .font(.system(size: 12.5))
                    .accessibilityHidden(true)
                Picker(L10n.t("缓存容量上限"), selection: Binding(
                    get: { appState.thumbnailCacheLimitMB },
                    set: { appState.setThumbnailCacheLimitMB($0) }
                )) {
                    ForEach(CacheMaintenancePolicy.limitMBOptions, id: \.self) { mb in
                        Text(cacheLimitLabel(mb)).tag(mb)
                    }
                    if !CacheMaintenancePolicy.limitMBOptions.contains(appState.thumbnailCacheLimitMB) {
                        Text(cacheLimitLabel(appState.thumbnailCacheLimitMB)).tag(appState.thumbnailCacheLimitMB)
                    }
                }
                .labelsHidden()
                .accessibilityLabel(Text(L10n.t("缓存容量上限")))
                .frame(width: 120)
                Text(L10n.t("超出后按最近最少使用优先清理"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            .disabled(!appState.thumbnailCacheAutoCleanEnabled)
            .opacity(appState.thumbnailCacheAutoCleanEnabled ? 1 : 0.6)

            SettingToggleRow(
                title: L10n.t("自动清理孤立缩略图"),
                subtitle: L10n.t("删除壁纸库中已不存在的壁纸留下的缓存缩略图"),
                isOn: Binding(
                    get: { appState.thumbnailCacheRemoveOrphans },
                    set: { appState.setThumbnailCacheRemoveOrphans($0) }
                )
            )

            HStack(spacing: 10) {
                Button {
                    cleanOrphanThumbnailsNow()
                } label: {
                    Label(L10n.t("清理孤立与过期缓存"), systemImage: "sparkles")
                }
                .controlSize(.small)
                .disabled(isCleaningThumbnailCache || appState.thumbnailCacheManager.isMaintaining)
                .accessibilityHint(Text(L10n.t("清理已删除壁纸的孤立缩略图，并按当前容量上限回收最久未使用的缓存")))
                if isCleaningThumbnailCache || appState.thumbnailCacheManager.isMaintaining {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel(Text(L10n.t("正在清理缓存")))
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func cacheLimitLabel(_ mb: Int) -> String {
        if mb >= 1024, mb % 1024 == 0 {
            return "\(mb / 1024) GB"
        }
        return "\(mb) MB"
    }

    @MainActor
    private func refreshStorage() async {
        let library = appState.library
        let breakdown = await Task.detached(priority: .utility) { library.storageBreakdown }.value
        guard !Task.isCancelled else { return }
        storage = breakdown
        thumbnailCacheSizeText = ByteCountFormatter.string(fromByteCount: breakdown.thumbnails, countStyle: .file)
    }

    private func cleanOrphanThumbnailsNow() {
        guard !isCleaningThumbnailCache else { return }
        isCleaningThumbnailCache = appState.cleanThumbnailCacheManually { _ in
            isCleaningThumbnailCache = false
            Task { await refreshStorage() }
        }
    }

    private func clearAllThumbnails() {
        isCleaningThumbnailCache = true
        appState.clearThumbnailCache {
            isCleaningThumbnailCache = false
            Task { await refreshStorage() }
        }
    }

    // MARK: - 关于

    private var aboutSection: some View {
        PanelCard(title: L10n.t("settings.about"), systemImage: "info.circle") {
            HStack(alignment: .top, spacing: 14) {
                AppLogoView(size: 52)
                VStack(alignment: .leading, spacing: 5) {
                    Text("DeskGlow \(AppInfo.version)")
                        .font(.system(size: 14, weight: .semibold))
                    Text(L10n.t("一款本地优先的 macOS 壁纸与动态桌面工具：支持静态图片、动态视频、跨屏延展、多显示器独立壁纸、播放列表、自动轮换、按时间段切换，以及全屏 / 电池 / 锁屏自动暂停。"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(L10n.t("所有壁纸均保存在本机，不上传、不联网、无订阅。"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}


/// 自动备份列表弹窗：显示每份备份的时间，点击即可恢复。
private struct StateBackupsSheet: View {
    let backups: [URL]
    let onRestore: (URL) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.t("恢复自动备份"))
                    .font(.system(size: 16, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Text(L10n.t("自动备份最多保留 5 份（间隔 30 分钟）；导入配置或恢复备份前的当前配置也会保存为「操作前备份」。"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Divider().opacity(0.5)
            if backups.isEmpty {
                Text(L10n.t("还没有自动备份。配置保存几次后这里会出现记录。"))
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 36)
            } else {
                ForEach(backups, id: \.self) { url in
                    HStack {
                        Image(systemName: "doc.badge.clock")
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        Text(label(for: url))
                            .font(.system(size: 12.5))
                            .monospacedDigit()
                        Spacer()
                        Button(L10n.t("恢复")) {
                            onRestore(url)
                        }
                        .controlSize(.small)
                    }
                    .padding(8)
                    .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
            }
            HStack {
                Spacer()
                Button(L10n.t("关闭")) { dismiss() }
            }
        }
        .padding(20)
        .frame(width: 420)
        .background(WindowBackground())
    }

    private func label(for url: URL) -> String {
        let raw = StateStore.timestamp(of: url)
        if raw > 0 {
            let date = Date(timeIntervalSince1970: TimeInterval(raw))
            let fmt = DateFormatter()
            fmt.dateFormat = "yyyy-MM-dd HH:mm:ss"
            let prefix = StateStore.isImportBackup(url) ? L10n.t("操作前备份") + " · " : ""
            return prefix + fmt.string(from: date)
        }
        return url.lastPathComponent
    }
}
