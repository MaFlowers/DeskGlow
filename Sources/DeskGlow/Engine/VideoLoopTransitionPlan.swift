import Foundation

/// 视频循环交叉淡化的纯时间计算（不依赖 AVFoundation，可直接做逻辑自检）。
struct VideoLoopTransitionPlan: Equatable, Sendable {
    static let defaultDuration: Double = 0.8
    static let allowedRange: ClosedRange<Double> = 0.2...2.5

    var enabled: Bool
    var duration: Double

    init(enabled: Bool, duration: Double) {
        self.enabled = enabled
        self.duration = Self.clampedDuration(duration)
    }

    static func clampedDuration(_ value: Double) -> Double {
        guard value.isFinite else { return defaultDuration }
        return min(allowedRange.upperBound, max(allowedRange.lowerBound, value))
    }

    /// 可进行硬切的播放范围。区间超过视频时长时回退到整段，短片段不强制叠化。
    static func playbackRange(loopStart: Double?, loopEnd: Double?, videoDuration: Double) -> (start: Double, end: Double)? {
        guard videoDuration.isFinite, videoDuration > 0 else { return nil }
        let start = max(0, loopStart ?? 0)
        let end = min(loopEnd ?? videoDuration, videoDuration)
        guard start.isFinite, end.isFinite, end > start else { return (0, videoDuration) }
        return (start, end)
    }

    /// 当前片段的有效区间（start, end）：优先自定义循环区间，否则整段视频。
    static func effectiveRange(loopStart: Double?, loopEnd: Double?, videoDuration: Double) -> (start: Double, end: Double)? {
        guard videoDuration.isFinite, videoDuration > 0.2 else { return nil }
        var start = max(0, loopStart ?? 0)
        if start >= videoDuration { start = 0 }
        let rawEnd = loopEnd ?? videoDuration
        let end = rawEnd.isFinite ? min(rawEnd, videoDuration) : videoDuration
        guard end - start >= 0.6 else { return nil }
        return (start, end)
    }

    /// 计算触发叠化的阈值与下一段起点。
    /// - Returns: `triggerAt` 为开始叠化的播放时刻；若区间太短或已越界则返回 nil（由调用方硬跳回起点兜底）。
    func schedule(loopStart: Double?, loopEnd: Double?, videoDuration: Double, currentSeconds: Double) -> (triggerAt: Double, nextStart: Double)? {
        guard enabled, duration > 0 else { return nil }
        guard let range = Self.effectiveRange(loopStart: loopStart, loopEnd: loopEnd, videoDuration: videoDuration) else {
            return nil
        }
        // 循环时长不超过叠化时长时，最多用一半区间做叠化；若仍小于 0.4 秒则不做叠化
        let segmentLength = range.end - range.start
        let effectiveDuration = min(duration, segmentLength * 0.45)
        guard effectiveDuration >= 0.2 else { return nil }
        let triggerAt = range.end - effectiveDuration
        // 当前播放位置已越界（例如刚加载或刚 seek），不在此处触发，由外层处理越界
        guard currentSeconds < range.end - 0.02 else { return nil }
        return (triggerAt, range.start)
    }

    /// 叠化进行中给定时刻的两层不透明度（主层淡出、次层淡入）。
    static func opacity(progress: Double) -> (outgoing: Float, incoming: Float) {
        let p = max(0, min(1, progress))
        return (Float(1 - p), Float(p))
    }
}
