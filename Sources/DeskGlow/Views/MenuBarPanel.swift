import SwiftUI
import AppKit

struct MenuBarPanel: View {
    var onOpenMainWindow: ((SidebarSection?) -> Void)? = nil
    @EnvironmentObject private var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            if let current = appState.featuredWallpaper {
                currentCard(current)
            } else {
                emptyCard
            }

            quickActions

            if appState.wallpapers.count > 1 {
                recentSection
            }

            Divider().opacity(0.5)

            footer
        }
        .padding(14)
        .frame(width: 324)
    }

    // MARK: - 头部

    private var header: some View {
        HStack(spacing: 9) {
            AppLogoView(size: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text("DeskGlow")
                    .font(.system(size: 13.5, weight: .semibold))
                HStack(spacing: 5) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 6, height: 6)
                    Text(statusLine)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if hasVideo || appState.isManuallyPaused {
                Button {
                    appState.togglePause()
                } label: {
                    Image(systemName: appState.isManuallyPaused ? "play.fill" : "pause.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 28, height: 28)
                        .background(Color.primary.opacity(0.06), in: Circle())
                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(appState.isManuallyPaused ? L10n.t("恢复动态壁纸") : L10n.t("暂停动态壁纸")))
                .help(appState.isManuallyPaused ? L10n.t("恢复动态壁纸") : L10n.t("暂停动态壁纸"))
            }
        }
    }

    private var hasVideo: Bool {
        !appState.collageEnabled && appState.activeWallpapers.contains { $0.kind == .video }
    }

    private var statusLine: String {
        if appState.activeWallpapers.isEmpty { return L10n.t("尚未应用壁纸") }
        if hasVideo && appState.isPlaybackPaused { return L10n.t("动态壁纸已暂停") }
        if appState.scheduleEnabled {
            let slot = TimeSlot.current(startHours: appState.scheduleStartHours)
            return L10n.t("时间段切换：%@", String(slot.label))
        }
        if appState.rotationEnabled { return L10n.t("自动轮换已开启") }
        return L10n.t("桌面壁纸运行中")
    }

    private var statusColor: Color {
        if appState.activeWallpapers.isEmpty { return .secondary }
        return hasVideo && appState.isPlaybackPaused ? .orange : .green
    }

    // MARK: - 当前壁纸

    private func currentCard(_ current: Wallpaper) -> some View {
        HStack(spacing: 10) {
            ThumbnailView(wallpaper: current, provider: appState.thumbnails)
                .frame(width: 82, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                )
            VStack(alignment: .leading, spacing: 3) {
                Text(current.shortName)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                Text("\(current.kindText) · \(current.resolutionText)")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button {
                appState.revealInFinder(current)
            } label: {
                Image(systemName: "folder")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 24, height: 24)
                    .background(Color.primary.opacity(0.07), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(L10n.t("在访达中显示")))
            .help(L10n.t("在访达中显示"))
        }
        .padding(9)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5)
        )
    }

    private var emptyCard: some View {
        HStack(spacing: 10) {
            IconTile(symbol: "photo.stack", size: 28, tint: .accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.t("还没有应用壁纸"))
                    .font(.system(size: 12.5, weight: .medium))
                Text(L10n.t("打开主窗口，导入你的壁纸并双击应用。"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5)
        )
    }

    // MARK: - 快捷操作

    private var quickActions: some View {
        VStack(spacing: 4) {
            if appState.wallpapers.count > 1 {
                HStack(spacing: 6) {
                    switchButton("backward.end.fill", title: L10n.t("action.previous")) {
                        appState.applyPreviousWallpaper()
                    }
                    .disabled(appState.previousWallpaperID == nil)
                    .opacity(appState.previousWallpaperID == nil ? 0.5 : 1)
                    switchButton("forward.end.fill", title: L10n.t("action.next"), primary: true) {
                        appState.rotateNow()
                    }
                    switchButton("shuffle", title: L10n.t("action.random")) {
                        appState.rotateRandom()
                    }
                }
                .padding(.bottom, 5)
            }
            PanelRowButton(symbol: "arrow.triangle.2.circlepath", title: appState.rotationEnabled ? L10n.t("关闭自动轮换") : L10n.t("开启自动轮换")) {
                appState.setRotationEnabled(!appState.rotationEnabled)
            }
            if !appState.scenes.isEmpty {
                Menu {
                    ForEach(appState.scenes) { scene in
                        Button {
                            appState.applyScene(scene.id)
                        } label: {
                            if scene.id == appState.currentSceneID {
                                Label(scene.name, systemImage: "checkmark")
                            } else {
                                Text(scene.name)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: "square.stack.3d.up")
                            .font(.system(size: 12, weight: .semibold))
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(DG.indigo)
                            .frame(width: 18)
                        Text(L10n.t("menu.scenes"))
                            .font(.system(size: 12.5))
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 7)
                    .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
            }
            PanelRowButton(symbol: "macwindow", title: L10n.t("action.openMainWindow")) {
                openMainWindow(section: nil)
            }
            PanelRowButton(symbol: "gearshape", title: L10n.t("设置…")) {
                openMainWindow(section: .settings)
            }
            PanelRowButton(symbol: "questionmark.circle", title: L10n.t("重新查看新手引导")) {
                appState.replayOnboarding()
                openMainWindow(section: nil)
            }
        }
    }

    private func switchButton(_ symbol: String, title: String, primary: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 10, weight: .semibold))
                Text(title).lineLimit(1)
            }
            .font(.system(size: 11.5, weight: .medium))
            .frame(maxWidth: .infinity, minHeight: 31)
            .foregroundStyle(primary ? DG.indigo : Color.primary)
            .background(primary ? DG.indigo.opacity(0.14) : Color.primary.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
    }

    private func openMainWindow(section: SidebarSection?) {
        if let onOpenMainWindow {
            onOpenMainWindow(section)
        } else {
            appState.activateApp()
        }
    }

    // MARK: - 最近使用

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.t("menu.quickSwitch"))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(appState.quickSwitchWallpapers) { item in
                        let isActive = appState.isUsing(item.id)
                        Button {
                            appState.apply(item)
                        } label: {
                            ThumbnailView(wallpaper: item, provider: appState.thumbnails)
                                .frame(width: 62, height: 40)
                                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .strokeBorder(
                                            isActive ? Color.accentColor : Color.primary.opacity(0.10),
                                            lineWidth: isActive ? 2 : 1
                                        )
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(item.shortName))
                        .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : [.isButton])
                        .help(item.shortName)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    // MARK: - 底部

    private var footer: some View {
        HStack {
            Text("v\(AppInfo.version)")
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
            Spacer()
            Button(L10n.t("action.quit")) {
                NSApp.terminate(nil)
            }
            .buttonStyle(.plain)
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
        }
    }
}

private struct PanelRowButton: View {
    let symbol: String
    let title: String
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(DG.indigo)
                    .frame(width: 18)
                Text(title)
                    .font(.system(size: 12.5))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isHovering ? Color.primary.opacity(0.07) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovering = hovering
            }
        }
    }
}
