import Foundation
import Vision
import CoreGraphics

/// 用 Vision 的显著性分析找出图片的「视觉焦点」位置，用于填充（裁切）模式下的智能焦点。
enum ImageSaliency {
    /// 返回归一化焦点（0...1，0.5 为居中）；失败时返回 nil。
    static func focusPoint(for image: CGImage) -> CGPoint? {
        let request = VNGenerateAttentionBasedSaliencyImageRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            Log.image.error("显著性分析失败 error=\(error.localizedDescription, privacy: .public)")
            return nil
        }
        guard let observation = request.results?.first,
              let salient = observation.salientObjects, !salient.isEmpty else {
            return nil
        }
        // 取面积最大的显著区域中心
        let best = salient.max { lhs, rhs in
            lhs.boundingBox.width * lhs.boundingBox.height < rhs.boundingBox.width * rhs.boundingBox.height
        }
        guard let box = best?.boundingBox else { return nil }
        return CGPoint(x: box.midX, y: box.midY)
    }

    /// 把焦点位置映射为 5 档 FillFocus（按离中心/边缘的偏移归类）。
    static func focus(from point: CGPoint) -> FillFocus {
        let dx = point.x - 0.5
        let dy = point.y - 0.5
        let threshold: CGFloat = 0.12
        if abs(dx) < threshold && abs(dy) < threshold { return .center }
        if abs(dx) > abs(dy) {
            return dx > 0 ? .right : .left
        }
        // Vision 的 y 轴向上：y 大表示偏上
        return dy > 0 ? .top : .bottom
    }

    /// 对图片 URL 做显著性分析，返回对应的 FillFocus（供智能焦点使用）。
    static func smartFocus(for url: URL) -> FillFocus {
        guard let image = ImageLoader.load(url: url, maxPixel: 512),
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let point = focusPoint(for: cg) else {
            return .center
        }
        return focus(from: point)
    }
}
