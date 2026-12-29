import SwiftUI
import AppKit

// MARK: - 首次启动引导（3 步分页，Apple 系统应用风格）

struct WelcomeView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step: Int = 0
    @State private var direction: Edge = .trailing
    @State private var appeared = false

    private let stepCount = 3

    var body: some View {
        VStack(spacing: 0) {
            topBar

            ZStack {
                switch step {
                case 0:
                    welcomeStep.transition(stepTransition)
                case 1:
                    importStep.transition(stepTransition)
                default:
                    readyStep.transition(stepTransition)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.86), value: step)

            bottomBar
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(L10n.t("欢迎使用 DeskGlow")))
        .frame(width: 720, height: 560)
        .background(OnboardingBackground())
        .onAppear {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.5)) { appeared = true }
        }
    }

    private var stepTransition: AnyTransition {
        if reduceMotion { return .identity }
        return .asymmetric(
            insertion: .move(edge: direction).combined(with: .opacity),
            removal: .move(edge: direction == .trailing ? .leading : .trailing).combined(with: .opacity)
        )
    }

    // MARK: - 顶部

    private var topBar: some View {
        HStack {
            Spacer()
            // 步骤指示点
            HStack(spacing: 7) {
                ForEach(0..<stepCount, id: \.self) { index in
                    Capsule()
                        .fill(index == step ? Color.accentColor : Color.primary.opacity(0.15))
                        .frame(width: index == step ? 20 : 7, height: 7)
                        .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.8), value: step)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(L10n.t("当前第 %@ 步，共 %@ 步", String(step + 1), String(stepCount))))
            }
            Spacer()
        }
        .overlay(alignment: .trailing) {
            Button {
                appState.completeOnboarding()
            } label: {
                Text(L10n.t("跳过"))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(step < stepCount - 1 ? 1 : 0)
            .disabled(step >= stepCount - 1)
            .padding(.trailing, 18)
            .keyboardShortcut(.cancelAction)
            .help(L10n.t("直接进入主界面"))
        }
        .padding(.top, 16)
    }

    // MARK: - 第 1 步：欢迎

    private var welcomeStep: some View {
        VStack(spacing: 22) {
            Spacer(minLength: 4)

            heroIcon

            VStack(spacing: 8) {
                Text(L10n.t("欢迎使用 DeskGlow"))
                    .font(.system(size: 28, weight: .bold))
                Text(L10n.t("把喜欢的图片和视频铺满桌面。\n全程本地运行，无账号、无订阅、不联网。"))
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
            }

            featureRow
                .padding(.top, 4)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 40)
    }

    private var heroIcon: some View {
        ZStack {
            // 柔和光晕
            Circle()
                .fill(Color.accentColor.opacity(0.16))
                .frame(width: 168, height: 168)
                .blur(radius: 28)
            Circle()
                .fill(Color.purple.opacity(0.10))
                .frame(width: 130, height: 130)
                .blur(radius: 22)
                .offset(x: 28, y: 12)
            AppLogoView(size: 112)
                .scaleEffect(appeared ? 1 : 0.86)
                .opacity(appeared ? 1 : 0)
        }
        .frame(height: 156)
    }

    private var featureRow: some View {
        HStack(alignment: .top, spacing: 10) {
            featureChip(symbol: "photo.stack", tint: .blue, title: L10n.t("本地壁纸库"), detail: L10n.t("图片、视频、整个文件夹，拖进来就能用"))
            featureChip(symbol: "play.rectangle.fill", tint: .purple, title: L10n.t("动态壁纸"), detail: L10n.t("MP4 / MOV 无缝循环，铺在图标下方"))
            featureChip(symbol: "display.2", tint: .teal, title: L10n.t("多显示器"), detail: L10n.t("相同、延展或每屏独立，随心搭配"))
            featureChip(symbol: "bolt.fill", tint: .orange, title: L10n.t("省电安静"), detail: L10n.t("全屏、电池、锁屏自动暂停"))
        }
    }

    private func featureChip(symbol: String, tint: Color, title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            IconTile(symbol: symbol, size: 28, tint: tint)
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
            Text(detail)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineSpacing(1.5)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 118, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.85))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5)
        )
    }

    // MARK: - 第 2 步：导入与使用

    private var importStep: some View {
        VStack(spacing: 18) {
            Spacer(minLength: 4)

            VStack(spacing: 6) {
                Text(L10n.t("三步开始使用"))
                    .font(.system(size: 26, weight: .bold))
                Text(L10n.t("导入壁纸后，双击卡片即可设为桌面壁纸。"))
                    .font(.system(size: 13.5))
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 10) {
                stepCard(
                    number: "1",
                    symbol: "square.and.arrow.down",
                    tint: .blue,
                    title: L10n.t("导入你的壁纸"),
                    detail: L10n.t("点击右上角「导入」，或直接把图片 / 视频 / 文件夹拖进窗口。素材会复制到本地壁纸库，原文件不受影响。")
                )
                stepCard(
                    number: "2",
                    symbol: "checkmark.circle",
                    tint: .green,
                    title: L10n.t("设为桌面壁纸"),
                    detail: L10n.t("在壁纸库双击任意卡片，或右键选择「设为桌面壁纸」。动态壁纸会自动循环播放并静音。")
                )
                stepCard(
                    number: "3",
                    symbol: "slider.horizontal.3",
                    tint: .purple,
                    title: L10n.t("按你的习惯调整"),
                    detail: L10n.t("左侧「正在使用」可设置多显示器、自动轮换与按时间段切换；「设置」里可开启开机启动、自定义全局快捷键与按应用自动切换。")
                )
            }
            .padding(.top, 2)

            HStack(spacing: 8) {
                Image(systemName: "lightbulb.fill")
                    .font(.system(size: 11))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.yellow)
                Text(L10n.t("小提示：悬停卡片可查看大图；右键可以收藏、重命名或加入播放列表。"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color.primary.opacity(0.045), in: Capsule())

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 44)
    }

    private func stepCard(number: String, symbol: String, tint: Color, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack(alignment: .topTrailing) {
                IconTile(symbol: symbol, size: 36, tint: tint)
                Text(number)
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(width: 15, height: 15)
                    .background(tint, in: Circle())
                    .overlay(Circle().strokeBorder(Color(nsColor: .windowBackgroundColor), lineWidth: 1.5))
                    .offset(x: 5, y: -5)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.85))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5)
        )
    }

    // MARK: - 第 3 步：完成

    private var readyStep: some View {
        VStack(spacing: 20) {
            Spacer(minLength: 0)

            ZStack {
                Circle()
                    .fill(Color.green.opacity(0.14))
                    .frame(width: 128, height: 128)
                    .blur(radius: 18)
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color.green.opacity(0.95), Color.teal.opacity(0.85)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 86, height: 86)
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.25), lineWidth: 0.5))
                    .shadow(color: Color.green.opacity(0.3), radius: 14, x: 0, y: 6)
                Image(systemName: "checkmark")
                    .font(.system(size: 38, weight: .bold))
                    .foregroundStyle(.white)
            }

            VStack(spacing: 8) {
                Text(L10n.t("一切就绪"))
                    .font(.system(size: 28, weight: .bold))
                Text(L10n.t("welcome.ready.description"))
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
            }

            VStack(spacing: 8) {
                summaryRow(symbol: "menubar.rectangle", title: L10n.t("菜单栏图标"), detail: L10n.t("随时查看当前壁纸、暂停或切换"))
                summaryRow(symbol: "keyboard", title: L10n.t("全局快捷键"), detail: L10n.t("⌃⌥N 下一张 · ⌃⌥B 暂停 / 恢复（在设置中开启）"))
                summaryRow(symbol: "arrow.clockwise", title: L10n.t("退出后保留壁纸"), detail: L10n.t("welcome.keep.description"))
            }
            .frame(maxWidth: 460)
            .padding(.top, 4)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 40)
    }

    private func summaryRow(symbol: String, title: String, detail: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(Color.accentColor)
                .frame(width: 22)
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .frame(width: 96, alignment: .leading)
            Text(detail)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    // MARK: - 底部导航

    private var bottomBar: some View {
        HStack(spacing: 10) {
            if step > 0 {
                Button {
                    goBack()
                } label: {
                    Label(L10n.t("上一步"), systemImage: "chevron.left")
                        .font(.system(size: 13, weight: .medium))
                        .padding(.horizontal, 4)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }

            Spacer(minLength: 0)

            if step == 0 {
                Button(L10n.t("开始使用")) {
                    goNext()
                }
                .buttonStyle(PrimaryActionStyle())
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
            } else if step == 1 {
                Button(L10n.t("下一步")) {
                    goNext()
                }
                .buttonStyle(.bordered)
                .controlSize(.large)

                Button(L10n.t("导入壁纸…")) {
                    appState.completeOnboarding()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        appState.importFromPanel()
                    }
                }
                .buttonStyle(PrimaryActionStyle())
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
            } else {
                Button(L10n.t("稍后再导入")) {
                    appState.completeOnboarding()
                }
                .buttonStyle(.bordered)
                .controlSize(.large)

                Button(L10n.t("导入壁纸…")) {
                    appState.completeOnboarding()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        appState.importFromPanel()
                    }
                }
                .buttonStyle(PrimaryActionStyle())
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 22)
        .padding(.top, 10)
    }

    private func goNext() {
        guard step < stepCount - 1 else { return }
        direction = .trailing
        withAnimation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.86)) {
            step += 1
        }
    }

    private func goBack() {
        guard step > 0 else { return }
        direction = .leading
        withAnimation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.86)) {
            step -= 1
        }
    }
}

// MARK: - 引导页背景（柔和渐变 + 细颗粒质感）

private struct OnboardingBackground: View {
    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            RadialGradient(
                colors: [Color.accentColor.opacity(0.10), Color.clear],
                center: .topLeading,
                startRadius: 20,
                endRadius: 420
            )
            RadialGradient(
                colors: [Color.purple.opacity(0.08), Color.clear],
                center: .bottomTrailing,
                startRadius: 20,
                endRadius: 420
            )
        }
        .ignoresSafeArea()
    }
}
