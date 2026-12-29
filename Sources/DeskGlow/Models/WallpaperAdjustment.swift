import Foundation

/// 壁纸图像调节参数（亮度、对比度、饱和度、色温、模糊）。
/// 纯值类型，不依赖 AppKit，方便逻辑自检与持久化。
struct WallpaperAdjustment: Codable, Hashable, Sendable {
    /// 亮度偏移，范围 -0.3 ... 0.3（默认 0）
    var brightness: Double = 0
    /// 对比度倍率，范围 0.5 ... 1.5（默认 1）
    var contrast: Double = 1
    /// 饱和度倍率，范围 0 ... 2（默认 1）
    var saturation: Double = 1
    /// 色温偏移（相对中性的偏移量），范围 -50 ... 50，正数偏暖、负数偏冷（默认 0）
    var temperature: Double = 0
    /// 高斯模糊半径（像素，相对目标屏幕），范围 0 ... 24（默认 0）
    var blur: Double = 0

    init(
        brightness: Double = 0,
        contrast: Double = 1,
        saturation: Double = 1,
        temperature: Double = 0,
        blur: Double = 0
    ) {
        self.brightness = brightness
        self.contrast = contrast
        self.saturation = saturation
        self.temperature = temperature
        self.blur = blur
    }

    static let neutral = WallpaperAdjustment()

    /// 是否等价于「不做任何调节」
    var isNeutral: Bool {
        brightness == 0 && contrast == 1 && saturation == 1 && temperature == 0 && blur == 0
    }

    /// 裁剪到合法范围，避免异常持久化数据导致画面异常。
    var normalized: WallpaperAdjustment {
        WallpaperAdjustment(
            brightness: Self.clamp(brightness, -0.3, 0.3),
            contrast: Self.clamp(contrast, 0.5, 1.5),
            saturation: Self.clamp(saturation, 0.0, 2.0),
            temperature: Self.clamp(temperature, -50, 50),
            blur: Self.clamp(blur, 0, 24)
        )
    }

    private static func clamp(_ value: Double, _ lower: Double, _ upper: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(upper, max(lower, value))
    }

    // MARK: - Codable 兼容（字段缺失回退默认值）

    private enum CodingKeys: String, CodingKey {
        case brightness, contrast, saturation, temperature, blur
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            brightness: try c.decodeIfPresent(Double.self, forKey: .brightness) ?? 0,
            contrast: try c.decodeIfPresent(Double.self, forKey: .contrast) ?? 1,
            saturation: try c.decodeIfPresent(Double.self, forKey: .saturation) ?? 1,
            temperature: try c.decodeIfPresent(Double.self, forKey: .temperature) ?? 0,
            blur: try c.decodeIfPresent(Double.self, forKey: .blur) ?? 0
        )
        self = normalized
    }

    // MARK: - 映射到系统滤镜参数

    /// 色温映射到 Kelvin：D65 中性为 6500K，温度参数按 ±45K/单位线性映射并限制在舒适区间。
    var kelvin: Double {
        let t = normalized.temperature
        return min(8500, max(3800, 6500 + t * 40))
    }

    /// 色温偏暖偏冷的中性/目标 tint（沿用 D65 白点）。
    static let neutralKelvin: Double = 6500
}
