import SwiftUI
import AppKit

/// 可视化多屏布局：按显示器相对位置画出小示意图，点击屏幕卡片选中它。
struct DisplayLayoutMap: View {
    @EnvironmentObject private var appState: AppState

    private var unionRect: CGRect {
        appState.displays.reduce(CGRect.null) { $0.union($1.frame) }
    }

    var body: some View {
        let union = unionRect
        let scale = union.width > 0 && union.height > 0
            ? min(360 / union.width, 120 / union.height)
            : 1
        let mapWidth = max(1, union.width * scale)
        let mapHeight = max(1, union.height * scale)

        return ZStack(alignment: .topLeading) {
            ForEach(appState.displays) { display in
                let x = (display.frame.minX - union.minX) * scale
                // 屏幕坐标系 y 向上，SwiftUI y 向下
                let y = (union.maxY - display.frame.maxY) * scale
                let w = max(20, display.frame.width * scale)
                let h = max(14, display.frame.height * scale)
                let isFocused = appState.focusedDisplayID == display.id
                let assigned = appState.playingWallpaperForDisplay(display.id)

                Button {
                    appState.focusedDisplayID = display.id
                } label: {
                    VStack(spacing: 2) {
                        if let assigned {
                            ThumbnailView(wallpaper: assigned, provider: appState.thumbnails)
                                .frame(width: w, height: h)
                                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        } else {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(Color.primary.opacity(0.08))
                                .frame(width: w, height: h)
                                .overlay(
                                    Image(systemName: "display")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                )
                        }
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(
                                isFocused ? Color.accentColor : Color.primary.opacity(0.25),
                                lineWidth: isFocused ? 2 : 1
                            )
                    )
                }
                .buttonStyle(.plain)
                .offset(x: x, y: y)
                .accessibilityLabel(Text("\(display.name)，\(display.resolutionText)"))
                .accessibilityValue(Text(assigned?.shortName ?? L10n.t("未指定壁纸")))
                .accessibilityAddTraits(isFocused ? [.isButton, .isSelected] : [.isButton])
                .help("\(display.name) · \(display.resolutionText)")
            }
        }
        .frame(width: mapWidth, height: mapHeight, alignment: .topLeading)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .center)
        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(alignment: .bottomTrailing) {
            Text(L10n.t("点击屏幕选中"))
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .padding(6)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
        )
    }
}
