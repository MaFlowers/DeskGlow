import SwiftUI
import AppKit
import AVKit

/// 壁纸大图预览：展示原图、完整信息与快捷操作。
struct WallpaperPreviewView: View {
    let wallpaper: Wallpaper
    var navigationIDs: [UUID] = []
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var showTagEditor = false
    @State private var noteText = ""
    @State private var showNoteEditor = false
    @State private var currentID: UUID?

    private var displayed: Wallpaper {
        if let currentID, let item = appState.wallpaper(id: currentID) { return item }
        return appState.wallpaper(id: wallpaper.id) ?? wallpaper
    }

    private var order: [UUID] {
        if navigationIDs.isEmpty { return appState.wallpapers.map(\.id) }
        return navigationIDs.filter { appState.wallpaperIndex[$0] != nil }
    }

    private var canNavigate: Bool { order.count > 1 }

    private func navigate(by offset: Int) {
        let ids = order
        guard let index = ids.firstIndex(of: displayed.id), ids.count > 1 else { return }
        let next = ids[(index + offset + ids.count) % ids.count]
        currentID = next
        if appState.sidebarSection == .library { appState.selectedWallpaperID = next }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.6)
            HStack(spacing: 0) {
                previewArea
                Divider().opacity(0.6)
                infoPanel
            }
        }
        .frame(width: min(980, max(740, (NSScreen.main?.visibleFrame.width ?? 1080) - 72)),
               height: min(640, max(440, (NSScreen.main?.visibleFrame.height ?? 760) - 102)))
        .background(WindowBackground())
        .accessibilityElement(children: .contain)
        .onChange(of: currentID) { id in
            if let id, let item = appState.wallpaper(id: id) {
                AccessibilitySupport.announce(item.shortName)
            }
        }
        .onDisappear { stopVideo() }
        .sheet(isPresented: $showTagEditor) {
            TagEditorSheet(wallpaper: displayed, initialText: displayed.tags.joined(separator: "、"))
                .environmentObject(appState)
        }
        .sheet(isPresented: $showNoteEditor) {
            VStack(alignment: .leading, spacing: 12) {
                Text(L10n.t("编辑备注"))
                    .font(.system(size: 15, weight: .semibold))
                TextField(L10n.t("一句话描述这张壁纸"), text: $noteText)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Spacer()
                    Button(L10n.t("取消")) { showNoteEditor = false }
                    Button(L10n.t("保存")) {
                        appState.setNote(noteText, for: displayed.id)
                        showNoteEditor = false
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(18)
            .frame(width: 380)
            .background(WindowBackground())
        }
    }

    // MARK: - 头部

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: displayed.kindSymbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.accentColor)
            Text(displayed.shortName)
                .font(.system(size: 15, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.middle)
            PillBadge(text: displayed.kindText, background: Color.accentColor.opacity(0.85))
            Spacer()
            if canNavigate {
                if let position = order.firstIndex(of: displayed.id) {
                    Text("\(position + 1) / \(order.count)")
                        .font(.system(size: 12, weight: .medium)).monospacedDigit().foregroundStyle(.secondary)
                }
                Button {
                    navigate(by: -1)
                } label: {
                    Image(systemName: "chevron.left")
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.leftArrow, modifiers: [])
                .accessibilityLabel(Text(L10n.t("上一张壁纸")))
                .help(L10n.t("上一张（←）"))
                Button {
                    navigate(by: 1)
                } label: {
                    Image(systemName: "chevron.right")
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.rightArrow, modifiers: [])
                .accessibilityLabel(Text(L10n.t("下一张壁纸")))
                .help(L10n.t("下一张（→）"))
            }
            Button(L10n.t("关闭")) {
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    // MARK: - 预览区

    @State private var fullImage: CGImage?
    @State private var videoPlayer: AVPlayer?
    @State private var loadedVersion: Wallpaper.MediaVersion?
    @State private var loadFailed = false

    private var previewArea: some View {
        let item = displayed
        return ZStack {
            Color(white: 0.065)
            if loadedVersion == item.mediaVersion, loadFailed {
                VStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle").font(.title2)
                    Text(L10n.t("无法预览，请检查文件是否存在或可播放。"))
                }.foregroundStyle(.white)
            } else if loadedVersion == item.mediaVersion, let player = videoPlayer {
                VideoPlayer(player: player)
                    .accessibilityLabel(Text(item.shortName))
            } else if loadedVersion == item.mediaVersion, let image = fullImage {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .accessibilityLabel(Text("\(item.shortName)（\(item.kindText)，\(item.resolutionText)）"))
            } else {
                if let thumb = appState.thumbnails.image(for: item.id) {
                    Image(decorative: thumb, scale: 1)
                        .resizable().aspectRatio(contentMode: .fit).opacity(0.72)
                }
                ProgressView().controlSize(.large).colorScheme(.dark)
            }
        }
        .clipped()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: item.mediaVersion) { await load(item) }
    }

    private func stopVideo() {
        videoPlayer?.pause()
        videoPlayer?.replaceCurrentItem(with: nil)
        videoPlayer = nil
    }

    @MainActor
    private func load(_ item: Wallpaper) async {
        stopVideo()
        fullImage = nil
        loadedVersion = nil
        loadFailed = false
        // 快速连续按方向键时，跳过一闪而过的预览请求。
        do { try await Task.sleep(nanoseconds: 55_000_000) } catch { return }
        if item.kind == .video {
            let asset = AVURLAsset(url: item.url)
            let playable = (try? await asset.load(.isPlayable)) == true
            guard !Task.isCancelled else { return }
            if playable {
                let player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
                player.isMuted = true
                videoPlayer = player
                player.play()
            } else { loadFailed = true }
        } else {
            let image = await Task.detached(priority: .userInitiated) {
                ImageLoader.loadResult(url: item.url, maxPixel: 1800).cgImage
            }.value
            guard !Task.isCancelled else { return }
            fullImage = image
            loadFailed = image == nil
        }
        loadedVersion = item.mediaVersion
    }

    // MARK: - 信息面板

    private var infoPanel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                infoRow(L10n.t("分辨率"), value: displayed.resolutionText, symbol: "rectangle.dashed")
                infoRow(L10n.t("类型"), value: displayed.kind.label, symbol: displayed.kindSymbol)
                infoRow(L10n.t("文件大小"), value: displayed.sizeText, symbol: "internaldrive")
                if let duration = displayed.durationText {
                    infoRow(L10n.t("时长"), value: duration, symbol: "clock")
                }
                if let folder = displayed.folderName {
                    infoRow(L10n.t("所在文件夹"), value: folder, symbol: "folder")
                }
                infoRow(L10n.t("添加时间"), value: dateText, symbol: "calendar")
                HStack(spacing: 6) {
                    Text(L10n.t("评分")).font(.system(size: 12)).foregroundStyle(.secondary)
                    ForEach(1...5, id: \.self) { value in
                        Button {
                            appState.setRating(displayed.rating == value ? 0 : value, for: displayed.id)
                        } label: {
                            Image(systemName: displayed.rating >= value ? "star.fill" : "star")
                                .foregroundStyle(displayed.rating >= value ? Color.orange : Color.secondary)
                                .frame(width: 20, height: 22)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(L10n.t("%@ 星", String(value))))
                        .help(displayed.rating == value ? L10n.t("清除评分") : L10n.t("%@ 星", String(value)))
                    }
                }

                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "tag")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .frame(width: 16)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(L10n.t("标签"))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                        Text(displayed.tags.isEmpty ? L10n.t("未添加") : displayed.tags.joined(separator: "、"))
                            .font(.system(size: 12.5))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Button(L10n.t("编辑")) {
                        showTagEditor = true
                    }
                    .controlSize(.mini)
                }
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "note.text")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .frame(width: 16)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(L10n.t("备注"))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                        Text(displayed.note.isEmpty ? L10n.t("未填写") : displayed.note)
                            .font(.system(size: 12.5))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Button(L10n.t("编辑")) {
                        noteText = displayed.note
                        showNoteEditor = true
                    }
                    .controlSize(.mini)
                }

                Divider().opacity(0.5)

                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.t("文件位置"))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(displayed.url.path)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .lineLimit(4)
                        .truncationMode(.middle)
                }

                Divider().opacity(0.5)

                VStack(alignment: .leading, spacing: 8) {
                    Button {
                        appState.apply(displayed)
                        dismiss()
                    } label: {
                        Label(L10n.t("设为桌面壁纸"), systemImage: "checkmark.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PrimaryActionStyle())
                    .disabled(loadFailed || appState.wallpaper(id: displayed.id) == nil)

                    HStack(spacing: 8) {
                        Button {
                            appState.toggleFavorite(displayed)
                        } label: {
                            Label(
                                appState.isFavorite(displayed.id) ? L10n.t("取消收藏") : L10n.t("收藏"),
                                systemImage: appState.isFavorite(displayed.id) ? "heart.fill" : "heart"
                            )
                        }
                        .controlSize(.small)

                        Button {
                            appState.revealInFinder(displayed)
                        } label: {
                            Label(L10n.t("在访达中显示"), systemImage: "folder")
                        }
                        .controlSize(.small)
                    }
                }
            }
            .padding(16)
        }
        .frame(width: 306)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.5))
    }

    private var dateText: String {
        let formatter = DateFormatter()
        formatter.dateFormat = L10n.t("yyyy 年 M 月 d 日 HH:mm")
        return formatter.string(from: displayed.dateAdded)
    }

    private func infoRow(_ title: String, value: String, symbol: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.system(size: 12.5))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }
}
