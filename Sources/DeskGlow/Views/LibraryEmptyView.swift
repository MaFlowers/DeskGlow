import SwiftUI

/// 首次使用时给出可操作的导入入口，插图仅由矢量路径组成，不依赖用户素材。
struct LibraryEmptyView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                landscape(colors: [Color(red: 0.96, green: 0.52, blue: 0.42), .orange], sun: false)
                    .rotationEffect(.degrees(-13)).offset(x: -49, y: 5)
                landscape(colors: [.teal, Color(red: 0.18, green: 0.63, blue: 0.88)], sun: false)
                    .rotationEffect(.degrees(13)).offset(x: 49, y: 5)
                landscape(colors: [Color(red: 0.25, green: 0.29, blue: 0.73),
                                   Color(red: 0.58, green: 0.52, blue: 0.96),
                                   Color(red: 1, green: 0.73, blue: 0.69)], sun: true)
                    .offset(y: -6)
            }
            .accessibilityHidden(true)
            .padding(.bottom, 34)
            Text(L10n.t("添加第一张壁纸"))
                .font(.system(size: 23, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            Text(L10n.t("将图片、视频或文件夹拖到窗口中，也可以从本机选择。"))
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 430)
                .padding(.top, 9)
            HStack(spacing: 15) {
                Button { appState.importFromPanel() } label: {
                    Label(L10n.t("导入壁纸"), systemImage: "plus")
                }
                .buttonStyle(PrimaryActionStyle())
                Button { appState.importFromPasteboard() } label: {
                    Label(L10n.t("从剪贴板导入"), systemImage: "doc.on.clipboard")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(DG.indigo)
                }
                .buttonStyle(.plain)
                .help("⇧⌘V")
            }
            .padding(.vertical, 22)
            .disabled(appState.isImporting)
            Label(L10n.t("仅保存在本机，不修改原文件"), systemImage: "lock")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func landscape(colors: [Color], sun: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        return ZStack {
            LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
            if sun {
                Circle().fill(Color.white.opacity(0.90)).frame(width: 22, height: 22).offset(x: 35, y: -13)
            }
            Path { path in
                path.move(to: CGPoint(x: 0, y: 69))
                path.addCurve(to: CGPoint(x: 144, y: 49), control1: CGPoint(x: 49, y: 7), control2: CGPoint(x: 69, y: 98))
                path.addLine(to: CGPoint(x: 144, y: 100))
                path.addLine(to: CGPoint(x: 0, y: 100))
            }.fill(Color(red: 0.18, green: 0.14, blue: 0.5).opacity(0.53))
            Path { path in
                path.move(to: CGPoint(x: 0, y: 83))
                path.addCurve(to: CGPoint(x: 144, y: 65), control1: CGPoint(x: 74, y: 83), control2: CGPoint(x: 87, y: 31))
                path.addLine(to: CGPoint(x: 144, y: 100))
                path.addLine(to: CGPoint(x: 0, y: 100))
            }.fill(Color(red: 0.09, green: 0.12, blue: 0.35).opacity(0.77))
        }
        .frame(width: 144, height: 94)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.white.opacity(0.96), lineWidth: 3))
        .shadow(color: Color.black.opacity(0.16), radius: 9, x: 0, y: 5)
    }
}
