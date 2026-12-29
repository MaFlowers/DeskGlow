import Foundation

/// 壁纸主色调色系，用于按颜色筛选壁纸库。
enum ColorFamily: String, Codable, CaseIterable, Identifiable, Sendable {
    case red
    case orange
    case yellow
    case green
    case cyan
    case blue
    case purple
    case pink
    case brown
    case white
    case black
    case gray

    var id: String { rawValue }

    var label: String {
        switch self {
        case .red: return L10n.t("红色")
        case .orange: return L10n.t("橙色")
        case .yellow: return L10n.t("黄色")
        case .green: return L10n.t("绿色")
        case .cyan: return L10n.t("青色")
        case .blue: return L10n.t("蓝色")
        case .purple: return L10n.t("紫色")
        case .pink: return L10n.t("粉色")
        case .brown: return L10n.t("棕色")
        case .white: return L10n.t("白色")
        case .black: return L10n.t("黑色")
        case .gray: return L10n.t("灰色")
        }
    }

    /// 用于色板展示的 sRGB 分量（0...1）。
    var swatchRGB: (r: Double, g: Double, b: Double) {
        switch self {
        case .red: return (0.90, 0.22, 0.21)
        case .orange: return (0.96, 0.55, 0.15)
        case .yellow: return (0.95, 0.80, 0.18)
        case .green: return (0.24, 0.72, 0.34)
        case .cyan: return (0.15, 0.76, 0.80)
        case .blue: return (0.22, 0.48, 0.92)
        case .purple: return (0.58, 0.32, 0.86)
        case .pink: return (0.95, 0.42, 0.66)
        case .brown: return (0.52, 0.34, 0.20)
        case .white: return (0.95, 0.95, 0.96)
        case .black: return (0.12, 0.12, 0.14)
        case .gray: return (0.55, 0.56, 0.58)
        }
    }

    var isNeutralSwatch: Bool {
        self == .white || self == .gray || self == .black
    }

    /// 按 HSV 色相/饱和度/明度划分色系（hue 单位为度，0..<360）。
    static func classify(hue: Double, saturation: Double, value: Double) -> ColorFamily {
        let h = hue.truncatingRemainder(dividingBy: 360)
        let hue360 = h < 0 ? h + 360 : h
        let s = min(1, max(0, saturation))
        let v = min(1, max(0, value))

        if v <= 0.12 { return .black }
        if s < 0.14 {
            if v >= 0.86 { return .white }
            if v <= 0.15 { return .black }
            return .gray
        }
        // 深暗的橙黄色归为棕色
        if hue360 >= 15 && hue360 < 45 && v < 0.56 {
            return .brown
        }
        switch hue360 {
        case ..<15, 345...: return .red
        case 15..<42: return .orange
        case 42..<68: return .yellow
        case 68..<158: return .green
        case 158..<195: return .cyan
        case 195..<252: return .blue
        case 252..<292: return .purple
        default: return .pink
        }
    }

    static func classify(r: Int, g: Int, b: Int) -> ColorFamily {
        let rf = Double(min(255, max(0, r))) / 255.0
        let gf = Double(min(255, max(0, g))) / 255.0
        let bf = Double(min(255, max(0, b))) / 255.0
        let maxV = max(rf, gf, bf)
        let minV = min(rf, gf, bf)
        let delta = maxV - minV
        let s = maxV <= 0 ? 0 : delta / maxV
        var h: Double = 0
        if delta > 0 {
            if maxV == rf {
                h = 60 * ((gf - bf) / delta).truncatingRemainder(dividingBy: 6)
            } else if maxV == gf {
                h = 60 * ((bf - rf) / delta + 2)
            } else {
                h = 60 * ((rf - gf) / delta + 4)
            }
        }
        if h < 0 { h += 360 }
        return classify(hue: h, saturation: s, value: maxV)
    }

    init?(hex: String) {
        guard let rgb = DominantColor.parseHex(hex) else { return nil }
        self = ColorFamily.classify(r: Int((rgb.r * 255).rounded()), g: Int((rgb.g * 255).rounded()), b: Int((rgb.b * 255).rounded()))
    }

    static func resolve(hex: String?, rawFamily: String?) -> ColorFamily? {
        if let rawFamily, let family = ColorFamily(rawValue: rawFamily) {
            return family
        }
        if let hex {
            return ColorFamily(hex: hex)
        }
        return nil
    }

    static func filter(_ wallpapers: [Wallpaper], family: ColorFamily) -> [Wallpaper] {
        wallpapers.filter { item in
            ColorFamily.resolve(hex: item.dominantColorHex, rawFamily: item.colorFamilyRaw) == family
        }
    }
}

/// 主色提取结果（不依赖 AppKit，便于逻辑自检直接验证）。
struct DominantColorResult: Equatable, Sendable {
    var hex: String
    var family: ColorFamily
}

enum DominantColor {
    static func hexString(r: Int, g: Int, b: Int) -> String {
        String(format: "#%02X%02X%02X", min(255, max(0, r)), min(255, max(0, g)), min(255, max(0, b)))
    }

    static func parseHex(_ raw: String) -> (r: Double, g: Double, b: Double)? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let value = UInt32(s, radix: 16) else { return nil }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        return (r, g, b)
    }

    /// 从像素采样中计算主色：按色系分桶、按饱和度加权投票，再对胜出桶内的像素求均值作为代表色。
    /// 相比全图直接求平均，避免「蓝天+绿树平均成灰绿」的浑浊结果。
    static func analyze(pixels: [(r: Int, g: Int, b: Int)]) -> DominantColorResult? {
        guard !pixels.isEmpty else { return nil }
        var buckets: [ColorFamily: (weight: Double, r: Double, g: Double, b: Double, count: Int)] = [:]

        for pixel in pixels {
            let r = min(255, max(0, pixel.r))
            let g = min(255, max(0, pixel.g))
            let b = min(255, max(0, pixel.b))
            let family = ColorFamily.classify(r: r, g: g, b: b)
            let rf = Double(r) / 255.0
            let gf = Double(g) / 255.0
            let bf = Double(b) / 255.0
            let maxV = max(rf, gf, bf)
            let minV = min(rf, gf, bf)
            let saturation = maxV <= 0 ? 0 : (maxV - minV) / maxV
            // 鲜艳颜色略加权；白色/黑色/灰色按 0.7 基础权重参与，避免彩色噪点压过大片纯色背景
            let weight = family.isNeutralSwatch ? 0.7 : (0.35 + saturation)
            let entry = buckets[family] ?? (0, 0, 0, 0, 0)
            buckets[family] = (
                entry.weight + weight,
                entry.r + Double(r),
                entry.g + Double(g),
                entry.b + Double(b),
                entry.count + 1
            )
        }

        guard let winner = buckets.max(by: { lhs, rhs in
            if abs(lhs.value.weight - rhs.value.weight) > 0.0001 {
                return lhs.value.weight < rhs.value.weight
            }
            return lhs.key.rawValue > rhs.key.rawValue
        }), winner.value.count > 0 else { return nil }

        let count = Double(winner.value.count)
        return DominantColorResult(
            hex: hexString(
                r: Int((winner.value.r / count).rounded()),
                g: Int((winner.value.g / count).rounded()),
                b: Int((winner.value.b / count).rounded())
            ),
            family: winner.key
        )
    }
}
