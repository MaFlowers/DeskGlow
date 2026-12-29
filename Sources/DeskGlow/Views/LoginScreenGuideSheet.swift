import SwiftUI
import AppKit

/// 登录界面与锁屏壁纸引导：说明公开 API 边界，并提供完全公开的替代方案。
struct LoginScreenGuideSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var isWorking = false
    @State private var feedbackMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                IconTile(symbol: "lock.display", size: 30, tint: .indigo)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.t("登录界面与锁屏壁纸"))
                        .font(.system(size: 16, weight: .semibold))
                    Text(L10n.t("基于 macOS 公开接口的可行方案与能力说明"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            PanelCard(
                title: L10n.t("为什么没有「一键强制设置登录界面壁纸」？"),
                systemImage: "info.circle",
                subtitle: nil
            ) {
                Text(L10n.t("macOS 没有提供直接修改登录窗口（Login Window）壁纸的公开接口。部分旧工具通过覆盖系统缓存目录中的 admin.png 实现，这属于未公开实现细节：既需要管理员密码提权，又会在切换桌面背景或系统更新后被重写失效。DeskGlow 坚持不使用私有接口、不索取 root 权限。"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 12) {
                actionRow(
                    step: "1",
                    title: L10n.t("将当前壁纸同步到 macOS 系统桌面"),
                    description: L10n.t("使用公开的 NSWorkspace 接口设置桌面背景（动态壁纸自动导出静态封面帧），锁屏和默认跟随桌面外观的登录界面会随之联动。"),
                    buttonTitle: L10n.t("同步到系统桌面"),
                    systemImage: "display"
                ) {
                    syncCurrentToSystem()
                }

                Divider().opacity(0.5)

                actionRow(
                    step: "2",
                    title: L10n.t("导出静态封面帧供系统设置选用"),
                    description: L10n.t("把当前壁纸导出成高清 PNG 图片，随后在「系统设置 → 墙纸」中手动添加为系统壁纸。"),
                    buttonTitle: L10n.t("导出封面帧…"),
                    systemImage: "square.and.arrow.up"
                ) {
                    exportCurrent()
                }

                Divider().opacity(0.5)

                actionRow(
                    step: "3",
                    title: L10n.t("打开系统设置「墙纸」面板"),
                    description: L10n.t("跳转 macOS 原生墙纸设置界面，由你亲自确认或调整系统壁纸与锁屏外观。"),
                    buttonTitle: L10n.t("打开墙纸设置"),
                    systemImage: "arrow.up.right.square"
                ) {
                    let ok = LockScreenLoginWallpaperService.openSystemWallpaperSettings()
                    if !ok {
                        feedbackMessage = L10n.t("无法打开系统设置，请手动进入「系统设置 → 墙纸」")
                    }
                }
            }

            if let feedbackMessage {
                Label(feedbackMessage, systemImage: "checkmark.circle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.green)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Spacer()
                Button(L10n.t("关闭")) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 580)
        .background(WindowBackground())
        .disabled(isWorking)
    }

    private func actionRow(
        step: String,
        title: String,
        description: String,
        buttonTitle: String,
        systemImage: String,
        action: @escaping () -> Void
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(step)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(Color.accentColor, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                Text(description)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    action()
                } label: {
                    Label(buttonTitle, systemImage: systemImage)
                }
                .controlSize(.small)
                .padding(.top, 2)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .contain)
    }

    private var targetWallpaper: Wallpaper? {
        appState.currentWallpaper ?? appState.wallpapers.first
    }

    private func syncCurrentToSystem() {
        guard let wallpaper = targetWallpaper else {
            feedbackMessage = L10n.t("请先导入或选择一张壁纸")
            return
        }
        isWorking = true
        Task { @MainActor in
            defer { isWorking = false }
            do {
                _ = try await LockScreenLoginWallpaperService.syncToSystemDesktop(
                    wallpaper: wallpaper,
                    stillFrameOffset: appState.stillFrame
                )
                feedbackMessage = L10n.t("已同步到 macOS 系统桌面。可点击第 3 步前往系统设置确认锁屏/登录显示效果。")
            } catch {
                feedbackMessage = L10n.t("同步失败：%@", error.localizedDescription)
            }
        }
    }

    private func exportCurrent() {
        guard let wallpaper = targetWallpaper else {
            feedbackMessage = L10n.t("请先导入或选择一张壁纸")
            return
        }
        Task { @MainActor in
            await LockScreenLoginWallpaperService.exportStillWithSavePanel(
                for: wallpaper,
                stillFrameOffset: appState.stillFrame
            )
            feedbackMessage = L10n.t("已导出静态封面帧，请在系统设置「墙纸」中选择这张图片。")
        }
    }
}
