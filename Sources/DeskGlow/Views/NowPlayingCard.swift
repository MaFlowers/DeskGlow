import SwiftUI

struct NowPlayingCard: View {
    @EnvironmentObject private var appState: AppState
    @State private var preview: Wallpaper?
    @State private var hoverPreview = false

    var body: some View {
        if let current = appState.featuredWallpaper {
            let card = RoundedRectangle(cornerRadius: 17, style: .continuous)
            HStack(spacing: 22) {
                artwork(current)
                details(current)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor), in: card)
            .overlay(card.strokeBorder(DG.hairline, lineWidth: 0.7))
            .sheet(item: $preview) { wallpaper in
                WallpaperPreviewView(wallpaper: wallpaper, navigationIDs: appState.collageEnabled ? appState.collageWallpaperIDs : [])
                    .environmentObject(appState)
            }
        } else {
            PanelCard(title: L10n.t("还没有应用壁纸"), systemImage: "display") {
                HStack {
                    Text(L10n.t("从下方显示器选择壁纸，或双击壁纸库中的图片。"))
                        .font(.system(size: 12.5)).foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        appState.libraryFilter = .all
                        appState.sidebarSection = .library
                    } label: { Label(L10n.t("前往壁纸库"), systemImage: "square.grid.2x2") }
                    .buttonStyle(PrimaryActionStyle())
                }
            }
        }
    }

    private func artwork(_ item: Wallpaper) -> some View {
        Button {
            preview = item
        } label: {
            Color.clear
                .aspectRatio(16 / 9, contentMode: .fit)
                .frame(minWidth: 252, idealWidth: 312, maxWidth: 355)
                .overlay {
                    if appState.collageEnabled {
                        let items = WallpaperRules.collageItems(appState.collageWallpaperIDs, wallpapers: appState.wallpapers)
                        if items.count == 4 {
                            VStack(spacing: 1) {
                                HStack(spacing: 1) { thumbnail(items[0]); thumbnail(items[1]) }
                                HStack(spacing: 1) { thumbnail(items[2]); thumbnail(items[3]) }
                            }
                        }
                    } else { thumbnail(item) }
                }
                .overlay(alignment: .topLeading) {
                    PillBadge(text: appState.collageEnabled ? L10n.t("2×2 拼贴壁纸") : item.kindText,
                              systemImage: appState.collageEnabled ? "square.grid.2x2.fill" : item.kindSymbol)
                        .padding(10)
                }
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 27, height: 27)
                        .background(.black.opacity(hoverPreview ? 0.72 : 0.42), in: Circle())
                        .padding(9)
                }
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(.plain)
        .layoutPriority(0.5)
        .help(L10n.t("查看大图"))
        .onHover { hoverPreview = $0 }
        .accessibilityLabel(Text(L10n.t("查看大图") + " " + item.shortName))
    }

    private func thumbnail(_ item: Wallpaper) -> some View {
        ThumbnailView(wallpaper: item, provider: appState.thumbnails)
    }

    private func details(_ item: Wallpaper) -> some View {
        let isVideo = item.kind == .video && !appState.collageEnabled
        let isFavorite = appState.isFavorite(item.id)
        let paused = isVideo && appState.shouldPausePlayback
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Circle().fill(paused ? Color.orange : .green).frame(width: 7, height: 7)
                Text(L10n.t("当前桌面"))
                if appState.rotationEnabled && !appState.collageEnabled {
                    Text("·")
                    Label(appState.rotationInterval.label, systemImage: "arrow.triangle.2.circlepath")
                }
            }
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(.secondary)

            Text(appState.collageEnabled ? L10n.t("2×2 拼贴壁纸") : item.shortName)
                .font(.system(size: 21, weight: .bold))
                .lineLimit(1).truncationMode(.middle)
                .help(item.shortName)
            if appState.collageEnabled {
                Text(appState.activeWallpapers.map(\.shortName).joined(separator: " · "))
                    .lineLimit(1).font(.system(size: 12)).foregroundStyle(.secondary)
            } else {
                HStack(spacing: 7) {
                    infoChip(item.resolutionText, symbol: "rectangle.dashed")
                    infoChip(item.sizeText, symbol: "internaldrive")
                    if let duration = item.durationText { infoChip(duration, symbol: "clock") }
                }
                .lineLimit(1)
            }

            HStack(spacing: 7) {
                if appState.collageEnabled {
                    Button { appState.setCollage(enabled: false) } label: {
                        Label(L10n.t("退出拼贴"), systemImage: "rectangle")
                    }.buttonStyle(PrimaryActionStyle())
                } else {
                    CompactActionButton(symbol: "backward.end.fill", title: L10n.t("回到上一张壁纸")) {
                        appState.applyPreviousWallpaper()
                    }.disabled(appState.previousWallpaperID == nil)
                    if isVideo {
                        CompactActionButton(symbol: appState.isManuallyPaused ? "play.fill" : "pause.fill",
                                            title: appState.isManuallyPaused ? L10n.t("恢复播放") : L10n.t("暂停播放")) {
                            appState.togglePause()
                        }
                        .disabled(appState.shouldPausePlayback && !appState.isManuallyPaused)
                    }
                    Button { appState.rotateNow() } label: {
                        Label(L10n.t("换一张"), systemImage: "forward.end.fill")
                    }
                    .buttonStyle(PrimaryActionStyle())
                    .disabled(appState.wallpapers.count < 2)
                    CompactActionButton(symbol: "shuffle", title: L10n.t("随机换一张壁纸")) {
                        appState.rotateRandom()
                    }.disabled(appState.wallpapers.count < 2)
                    Divider().frame(height: 17).padding(.horizontal, 2)
                    CompactActionButton(symbol: isFavorite ? "heart.fill" : "heart",
                                        title: isFavorite ? L10n.t("取消收藏") : L10n.t("收藏"),
                                        color: isFavorite ? .pink : .primary) { appState.toggleFavorite(item) }
                    CompactActionButton(symbol: "folder", title: L10n.t("在访达中显示")) { appState.revealInFinder(item) }
                }
            }
            .padding(.top, 4)
            if paused {
                Label(pauseReasonText, systemImage: "pause.circle")
                    .font(.system(size: 11.5)).foregroundStyle(.orange)
            }
            if let rule = appState.appRuleWallpaper {
                Label(L10n.t("当前应用命中规则，临时显示「%@」", rule.shortName), systemImage: "app.badge")
                    .font(.system(size: 11.5)).foregroundStyle(DG.indigo)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .layoutPriority(0)
    }

    private var pauseReasonText: String {
        if appState.isManuallyPaused { return L10n.t("已手动暂停动态壁纸播放") }
        if appState.isFullscreenAppActive && appState.pauseOnFullscreen { return L10n.t("检测到全屏应用，已自动暂停") }
        if appState.isOnBattery && appState.pauseOnBattery { return L10n.t("正在使用电池供电，已自动暂停") }
        if appState.isScreenLocked && appState.pauseOnBatteryLockScreen { return L10n.t("屏幕已锁定，已自动暂停") }
        return L10n.t("动态壁纸已暂停")
    }

    private func infoChip(_ text: String, symbol: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 10))
            Text(text)
                .font(.system(size: 11))
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 7)
        .padding(.vertical, 3.5)
        .background(Color.primary.opacity(0.055), in: Capsule())
    }

}
