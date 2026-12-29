import SwiftUI
import AppKit

/// 添加定时任务：选择时间（小时/分钟）与目标（单张壁纸或播放列表）。
struct AddScheduledTaskSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @Binding var hour: Int
    @Binding var minute: Int
    @Binding var wallpaperID: UUID?
    @Binding var playlistID: UUID?
    let onAdd: () -> Void

    private var usablePlaylists: [Playlist] { appState.playlists.filter { !$0.wallpaperIDs.isEmpty } }
    private var validTarget: Bool {
        if let playlistID { return usablePlaylists.contains { $0.id == playlistID } }
        return appState.wallpaper(id: wallpaperID) != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.t("添加定时任务"))
                    .font(.system(size: 16, weight: .semibold))
                Text(L10n.t("每天到点自动切换到指定的壁纸或播放列表。"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 10) {
                Text(L10n.t("时间"))
                    .font(.system(size: 12.5))
                Picker(L10n.t("小时"), selection: $hour) {
                    ForEach(0..<24, id: \.self) { h in
                        Text(String(format: "%02d", h)).tag(h)
                    }
                }
                .labelsHidden()
                .accessibilityLabel(Text(L10n.t("小时")))
                .frame(width: 70)
                Text(":")
                    .font(.system(size: 14, weight: .semibold))
                Picker(L10n.t("分钟"), selection: $minute) {
                    ForEach(0..<60, id: \.self) { m in
                        Text(String(format: "%02d", m)).tag(m)
                    }
                }
                .labelsHidden()
                .accessibilityLabel(Text(L10n.t("分钟")))
                .frame(width: 70)
                Spacer()
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.t("目标"))
                    .font(.system(size: 12.5))
                Picker(L10n.t("目标类型"), selection: Binding(
                    get: { playlistID == nil ? 0 : 1 },
                    set: { value in
                        if value == 1 {
                            playlistID = usablePlaylists.first?.id
                        } else {
                            playlistID = nil
                            if wallpaperID == nil { wallpaperID = appState.wallpapers.first?.id }
                        }
                    }
                )) {
                    Text(L10n.t("单张壁纸")).tag(0)
                    Text(L10n.t("播放列表")).tag(1).disabled(usablePlaylists.isEmpty)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityLabel(Text(L10n.t("目标类型")))

                if playlistID == nil {
                    WallpaperPickerMenu(title: L10n.t("壁纸"), selectedID: wallpaperID, allowClear: false, width: 285) { id in
                        wallpaperID = id
                    }
                } else {
                    Picker(L10n.t("播放列表"), selection: Binding(
                        get: { playlistID ?? usablePlaylists.first?.id },
                        set: { playlistID = $0 }
                    )) {
                        ForEach(usablePlaylists) { playlist in
                            Text("\(playlist.name)（\(playlist.wallpaperIDs.count)）").tag(Optional(playlist.id))
                        }
                    }
                    .labelsHidden()
                    .accessibilityLabel(Text(L10n.t("播放列表")))
                }
                if usablePlaylists.isEmpty {
                    Text(L10n.t("创建含壁纸的播放列表后，可在这里选择列表。"))
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }

            HStack {
                Spacer()
                Button(L10n.t("取消")) {
                    dismiss()
                }
                Button(L10n.t("添加")) {
                    onAdd()
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!validTarget)
            }
        }
        .padding(20)
        .frame(width: 420)
        .background(WindowBackground())
    }
}
