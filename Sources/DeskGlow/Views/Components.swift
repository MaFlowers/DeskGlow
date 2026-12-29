import SwiftUI
import AppKit

// MARK: - 应用标识

struct AppLogoView: View {
    var size: CGFloat = 32

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
        ZStack {
            shape.fill(DG.brandGradient)
            // 顶部柔和高光，模拟系统图标的玻璃质感
            shape.fill(
                LinearGradient(
                    colors: [Color.white.opacity(0.28), Color.white.opacity(0.0)],
                    startPoint: .top,
                    endPoint: .center
                )
            )
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: size * 0.44, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.white)
                .shadow(color: Color.black.opacity(0.18), radius: size * 0.03, x: 0, y: size * 0.02)
        }
        .frame(width: size, height: size)
        .overlay(shape.strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5))
        .shadow(color: Color.black.opacity(0.20), radius: size * 0.12, x: 0, y: size * 0.06)
        .accessibilityHidden(true)
    }
}

// MARK: - 缩略图

struct ThumbnailView: View {
    let wallpaper: Wallpaper
    let provider: ThumbnailProvider

    var body: some View {
        // 同一个视图位置换图时也必须重置状态，避免旧订阅回调覆盖新缩略图。
        VisibleThumbnail(wallpaper: wallpaper, provider: provider)
            .id(wallpaper.mediaVersion)
    }
}

private struct VisibleThumbnail: View {
    let wallpaper: Wallpaper
    let provider: ThumbnailProvider
    @State private var thumbnail: CGImage?
    @State private var isVisible = false

    var body: some View {
        // 用 Color.clear 作为尺寸容器：缩略图只填充被分配到的空间，
        // 不让图片原始像素尺寸（720×468）影响父布局的理想尺寸（Menu / fixedSize 场景尤其重要）。
        Color.clear
            .overlay {
                if let cgImage = thumbnail {
                    // 用 NSImage 包装并给定一个小的显示尺寸：CGImage 的像素尺寸（720×468）
                    // 会通过 Image(decorative:scale:1) 成为理想尺寸，在 Menu / fixedSize 标签里
                    // 把整个按钮撑到原图大小（896×468），导致「每个显示器独立」卡片布局错乱。
                    Image(nsImage: NSImage(cgImage: cgImage, size: NSSize(
                        width: 44,
                        height: 44 * CGFloat(cgImage.height) / CGFloat(max(cgImage.width, 1))
                    )))
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .transition(.opacity)
                        .accessibilityHidden(true)
                } else {
                    ZStack {
                        LinearGradient(
                            colors: [
                                Color(red: 0.24, green: 0.28, blue: 0.40),
                                Color(red: 0.12, green: 0.14, blue: 0.22)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        Image(systemName: wallpaper.kindSymbol)
                            .font(.system(size: 24, weight: .medium))
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(.white.opacity(0.45))
                    }
                }
            }
            .clipped()
            .contentShape(Rectangle())
            .accessibilityHidden(true)
            .onAppear { isVisible = true; requestImage() }
            .onDisappear { isVisible = false; thumbnail = nil }
            .onReceive(provider.changes) { changed in
                guard isVisible else { return }
                if changed == nil { requestImage() }
                else if changed == wallpaper.id { thumbnail = provider.image(for: wallpaper.id) }
            }
    }

    private func requestImage() {
        thumbnail = provider.image(for: wallpaper.id)
        if thumbnail == nil { provider.request(wallpaper) }
    }
}

// MARK: - 小徽章

struct PillBadge: View {
    let text: String
    var systemImage: String? = nil
    var background: Color = Color.black.opacity(0.64)

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 9, weight: .bold))
            }
            Text(text)
                .font(.system(size: 10.5, weight: .semibold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 7)
        .padding(.vertical, 3.5)
        .background(background, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 卡片容器

struct PanelCard<Content: View>: View {
    let title: String
    var systemImage: String? = nil
    var subtitle: String? = nil
    private let content: () -> Content

    init(
        title: String,
        systemImage: String? = nil,
        subtitle: String? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.systemImage = systemImage
        self.subtitle = subtitle
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 9) {
                if let systemImage {
                    IconTile(symbol: systemImage, size: 24)
                        .accessibilityHidden(true)
                }
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            content()
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5)
        )
        .shadow(color: Color.black.opacity(0.025), radius: 4, x: 0, y: 1)
    }
}

// MARK: - 设置开关行

struct SettingToggleRow: View {
    let title: String
    var subtitle: String? = nil
    @Binding var isOn: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13))
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                isOn.toggle()
            }
            .accessibilityHidden(true)
            Spacer(minLength: 12)
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .accessibilityLabel(Text(title))
                .accessibilityHint(Text(subtitle ?? ""))
        }
    }
}

// MARK: - 壁纸下拉选择器

// MARK: - 轻提示

struct ToastOverlay: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var status: (symbol: String, color: Color) {
        switch appState.toastKind {
        case .info: return ("info.circle.fill", DG.indigo)
        case .warning: return ("exclamationmark.triangle.fill", .orange)
        case .success: return ("checkmark.circle.fill", .green)
        }
    }

    var body: some View {
        Group {
            if let message = appState.toastMessage {
                HStack(spacing: 8) {
                    Image(systemName: status.symbol)
                        .font(.system(size: 14, weight: .semibold))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(status.color)
                        .accessibilityHidden(true)
                    Text(message)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(3)
                        .textSelection(.enabled)
                    if let title = appState.toastActionTitle {
                        Button(title) {
                            appState.performToastAction()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(DG.indigo)
                        .fixedSize()
                    }
                    Button { appState.dismissToast() } label: {
                        Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 19, height: 19).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(L10n.t("关闭")))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
                .shadow(color: Color.black.opacity(0.16), radius: 16, x: 0, y: 6)
                .padding(.bottom, 22)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .id(message)
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.82), value: appState.toastMessage)
        .onChange(of: appState.toastMessage) { message in
            if let message {
                AccessibilitySupport.announce(message)
            }
        }
    }
}

// MARK: - 空状态

struct EmptyStateView: View {
    let symbol: String
    let title: String
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color.accentColor.opacity(0.16), Color.accentColor.opacity(0.05)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 88, height: 88)
                Circle()
                    .strokeBorder(Color.accentColor.opacity(0.18), lineWidth: 0.5)
                    .frame(width: 88, height: 88)
                Image(systemName: symbol)
                    .font(.system(size: 34, weight: .medium))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(Color.accentColor)
            }
            Text(title)
                .font(.system(size: 18, weight: .semibold))
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineSpacing(2)
                .frame(maxWidth: 360)
            if let actionTitle, let action {
                Button(action: action) {
                    Label(actionTitle, systemImage: symbol == "magnifyingglass" ? "arrow.counterclockwise" : "plus")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                }
                .buttonStyle(PrimaryActionStyle())
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
    }
}

// MARK: - 统一页头

struct PageHeader<Trailing: View>: View {
    let title: String
    let subtitle: String
    private let trailing: () -> Trailing

    init(title: String, subtitle: String, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 23, weight: .bold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .accessibilityAddTraits(.isHeader)
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 12)
            trailing()
        }
        .padding(.horizontal, 24)
        .padding(.top, 18)
        .padding(.bottom, 14)
    }
}

extension PageHeader where Trailing == EmptyView {
    init(title: String, subtitle: String) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = { EmptyView() }
    }
}

// MARK: - 背景

struct WindowBackground: View {
    var body: some View {
        Color(nsColor: .windowBackgroundColor)
            .overlay(DG.indigo.opacity(0.022))
            .ignoresSafeArea()
    }
}
