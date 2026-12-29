import Foundation

/// 动态范围渲染策略（纯逻辑，便于逻辑自检直接验证）。
enum DynamicRangePreference: String, Codable, CaseIterable, Identifiable, Sendable {
    /// 自动：仅在屏幕支持 EDR、开启开关且图片/视频自身带 HDR headroom 时启用高动态范围。
    case automatic
    /// 标准动态范围（SDR）：始终按标准动态范围显示，避免 HDR 内容过亮。
    case sdr

    var id: String { rawValue }

    var label: String {
        switch self {
        case .automatic: return L10n.t("自动（跟随 HDR 内容）")
        case .sdr: return L10n.t("标准动态范围（SDR）")
        }
    }
}

/// 图层动态范围决策结果。
enum LayerDynamicRangeMode: Equatable, Sendable {
    case standard
    case automatic
    case constrainedHigh
    case high
}

struct HDRPolicy: Equatable, Sendable {
    var preference: DynamicRangePreference
    /// 屏幕是否支持 EDR（如 XDR 显示屏，或外接 HDR 屏允许 EDR）
    var screenSupportsEDR: Bool
    /// 内容自身是否带 HDR / EDR 标记（contentHeadroom > 1.0，或视频 PQ/HLG 传输特性）
    var contentHasHDRHeadroom: Bool

    /// 计算图层应使用的动态范围模式（对应 CALayer.preferredDynamicRange 或旧系统 wantsExtendedDynamicRangeContent）。
    var layerMode: LayerDynamicRangeMode {
        guard screenSupportsEDR else { return .standard }
        switch preference {
        case .sdr:
            return .standard
        case .automatic:
            // 桌面壁纸上叠加图标/窗口，使用 constrainedHigh 让系统调节亮度与其他内容共存，避免过曝刺眼
            return contentHasHDRHeadroom ? .constrainedHigh : .standard
        }
    }

    /// 是否需要在 CALayer 上显式指定 `contentsFormat` / `contentsColorSpace` 以保持色域准确。
    static func shouldUseWideColor(colorSpaceName: String?, hasExtendedRange: Bool) -> Bool {
        if hasExtendedRange { return true }
        guard let name = colorSpaceName?.lowercased() else { return false }
        return name.contains("p3") || name.contains("2020") || name.contains("wide") || name.contains("extended")
    }

    static func clampedHeadroom(_ headroom: Float) -> Float {
        guard headroom.isFinite else { return 1.0 }
        return min(16.0, max(1.0, headroom))
    }
}
