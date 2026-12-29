import CoreGraphics
import ImageIO
import QuartzCore
import AVFoundation
import AppKit

/// 色彩空间与 HDR 传输特性判定的纯逻辑函数（不依赖 AppKit，可纳入逻辑自检）。
enum ColorSpaceProfile {
    /// 判定视频轨道 formatDescription 中的 TransferFunction 是否为 HDR（PQ 或 HLG）。
    static func isHDRTransferFunction(_ name: String?) -> Bool {
        guard let lower = name?.lowercased() else { return false }
        return lower.contains("2100") || lower.contains("hlg") || lower.contains("pq") || lower.contains("st2084") || lower.contains("smpte2084")
    }

    /// 判定 CGImage 是否携带 HDR / EDR 信息（contentHeadroom > 1，或 PQ/HLG 色彩空间）。
    static func contentHeadroom(from cgImage: CGImage) -> Float {
        var headroom: Float = 1.0
        if #available(macOS 15.0, *) {
            let raw = cgImage.contentHeadroom
            if raw > 1.0 {
                headroom = HDRPolicy.clampedHeadroom(raw)
            }
        }
        if let space = cgImage.colorSpace {
            // 2100 PQ/HLG 空间解码后像素值可超过 1.0
            if space.usesITUR_2100TF, headroom <= 1.0 {
                headroom = 2.0
            }
        }
        return headroom
    }

    /// 描述图片色彩空间（供界面状态与日志展示）。
    static func describe(cgImage: CGImage) -> String {
        guard let space = cgImage.colorSpace, let name = space.name as String? else {
            return "Generic RGB"
        }
        if name.contains("sRGB") || name.contains("displayp3") || name.contains("DisplayP3") {
            return name
        }
        return String(describing: name)
    }
}

extension ColorSpaceProfile {
    // 便捷访问 CGColorSpace 底层函数
}

extension CGColorSpace {
    var usesITUR_2100TF: Bool {
        CGColorSpaceUsesITUR_2100TF(self)
    }

    var usesExtendedRange: Bool {
        CGColorSpaceUsesExtendedRange(self)
    }
}

/// 为壁纸图层统一配置显式色彩空间、像素格式与动态范围。
enum ColorSpaceRenderer {
    /// 对承载静态图的 CALayer 应用色彩与动态范围设置。
    /// - Parameters:
    ///   - layer: 目标图层（imageLayer / collage cell）
    ///   - cgImage: 原始 CGImage（包含原生 colorSpace 与 HDR 元数据）
    ///   - preference: 用户在设置中选择的动态范围策略
    ///   - screen: 图层所在屏幕（用于查询 EDR 能力）
    @MainActor
    static func apply(to layer: CALayer, cgImage: CGImage, preference: DynamicRangePreference, screen: NSScreen?) {
        let screenSupportsEDR = screen?.maximumExtendedDynamicRangeColorComponentValue ?? 1.0 > 1.05
            || screen?.maximumPotentialExtendedDynamicRangeColorComponentValue ?? 1.0 > 1.05
        let headroom = ColorSpaceProfile.contentHeadroom(from: cgImage)
        let policy = HDRPolicy(
            preference: preference,
            screenSupportsEDR: screenSupportsEDR,
            contentHasHDRHeadroom: headroom > 1.01
        )

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // contentsFormat 必须在线设置 contents 之前或同时设置，否则图层可能按默认 8-bit 分配缓冲
        applyDynamicRange(policy.layerMode, to: layer)
        layer.contentsFormat = headroom > 1.01 ? CALayerContentsFormat.RGBA16Float : CALayerContentsFormat.RGBA8Uint
        layer.contents = cgImage
        CATransaction.commit()
    }

    @MainActor
    static func applyVideo(to playerLayer: AVPlayerLayer, preference: DynamicRangePreference, screen: NSScreen?, contentIsHDR: Bool?) {
        let screenSupportsEDR = screen?.maximumExtendedDynamicRangeColorComponentValue ?? 1.0 > 1.05
            || screen?.maximumPotentialExtendedDynamicRangeColorComponentValue ?? 1.0 > 1.05
        // 视频流由 AVPlayer 解码输出，自动动态范围交给系统；显式 SDR 时强制 standard
        let mode: LayerDynamicRangeMode
        switch preference {
        case .sdr:
            mode = .standard
        case .automatic:
            if screenSupportsEDR, contentIsHDR != false {
                mode = .constrainedHigh
            } else {
                mode = .automatic
            }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        applyDynamicRange(mode, to: playerLayer)
        CATransaction.commit()
    }

    @MainActor
    private static func applyDynamicRange(_ mode: LayerDynamicRangeMode, to layer: CALayer) {
        if #available(macOS 26.0, *) {
            switch mode {
            case .standard: layer.preferredDynamicRange = .standard
            case .automatic: layer.preferredDynamicRange = .automatic
            case .constrainedHigh: layer.preferredDynamicRange = .constrainedHigh
            case .high: layer.preferredDynamicRange = .high
            }
            layer.toneMapMode = .automatic
        } else {
            // macOS 14–25：wantsExtendedDynamicRangeContent 仍是主接口（用 KVC 避免 macOS 26 SDK 的弃用警告）
            let enable = mode == .high || mode == .constrainedHigh
            layer.setValue(enable, forKey: "wantsExtendedDynamicRangeContent")
            if #available(macOS 15.0, *) {
                layer.toneMapMode = enable ? .ifSupported : .automatic
            }
        }
    }
}
