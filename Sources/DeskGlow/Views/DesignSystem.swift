import SwiftUI
import AppKit

// MARK: - 设计规范（参考 Apple HIG 与系统应用视觉）

enum DG {
    /// 品牌渐变：蓝紫粉，与应用图标一致
    static let brandGradient = LinearGradient(
        colors: [
            Color(red: 0.33, green: 0.45, blue: 1.00),
            Color(red: 0.60, green: 0.33, blue: 0.97),
            Color(red: 0.98, green: 0.44, blue: 0.58)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let indigo = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.67, green: 0.71, blue: 1, alpha: 1)
            : NSColor(srgbRed: 0.27, green: 0.30, blue: 0.77, alpha: 1)
    })
    static let accent = Color.accentColor
    static let hairline = Color.primary.opacity(0.08)
}

// MARK: - 图标块（类似系统设置 / 提示 App 的圆角彩色图标）

struct IconTile: View {
    let symbol: String
    var size: CGFloat = 26
    var tint: Color = .accentColor

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.29, style: .continuous)
        Image(systemName: symbol)
            .font(.system(size: size * 0.48, weight: .semibold))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(
                LinearGradient(
                    colors: [tint.opacity(0.96), tint.opacity(0.74)],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                in: shape
            )
            .overlay(shape.strokeBorder(Color.white.opacity(0.20), lineWidth: 0.5))
            .shadow(color: tint.opacity(0.28), radius: size * 0.14, x: 0, y: size * 0.06)
            .accessibilityHidden(true)
    }
}

// MARK: - 系统材质背景

struct VisualEffectView: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .sidebar
    var blendingMode: NSVisualEffectView.BlendingMode = .withinWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .followsWindowActiveState
        view.isEmphasized = false
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

// MARK: - 键帽

struct KeyCap: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .frame(minWidth: 24, minHeight: 24)
            .padding(.horizontal, 4)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
            )
    }
}

// MARK: - 可关闭的提示条

struct HintBanner: View {
    let symbol: String
    let title: String
    let message: String
    var tint: Color = .accentColor
    var onDismiss: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(tint)
                .frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                Text(message)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if let onDismiss {
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                        .background(Color.primary.opacity(0.06), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(L10n.t("不再显示")))
                .help(L10n.t("不再显示"))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(tint.opacity(0.18), lineWidth: 0.5)
        )
    }
}

// MARK: - 区块标题

struct SectionLabel: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.top, 14)
            .padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
    }
}

struct PrimaryActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .padding(.horizontal, 15)
            .frame(minHeight: 33)
            .background(
                LinearGradient(colors: [Color(red: 0.33, green: 0.38, blue: 0.87), Color(red: 0.38, green: 0.32, blue: 0.82)],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
            )
            .opacity(enabled ? (configuration.isPressed ? 0.78 : 1) : 0.65)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(Rectangle())
    }
}
