import AppKit
import QuartzCore
import CoreImage

/// 把 `WallpaperAdjustment` 映射为 Core Image 滤镜并挂到图层（静态图片、视频层、延展、拼贴通用）。
enum LayerAdjustments {
    static func apply(_ adjustment: WallpaperAdjustment, to layer: CALayer?) {
        guard let layer else { return }
        let value = adjustment.normalized
        if value.isNeutral {
            layer.filters = nil
            return
        }

        var filters: [CIFilter] = []

        // 颜色参数：亮度、对比度、饱和度
        if value.brightness != 0 || value.contrast != 1 || value.saturation != 1,
           let color = CIFilter(name: "CIColorControls") {
            color.setDefaults()
            color.name = "wallpaperColor"
            color.setValue(NSNumber(value: value.brightness), forKey: "inputBrightness")
            color.setValue(NSNumber(value: value.contrast), forKey: "inputContrast")
            color.setValue(NSNumber(value: value.saturation), forKey: "inputSaturation")
            filters.append(color)
        }

        // 色温：只在非中性时叠加，避免无谓开销
        if value.temperature != 0,
           let temp = CIFilter(name: "CITemperatureAndTint") {
            temp.setDefaults()
            temp.name = "wallpaperTemperature"
            temp.setValue(CIVector(x: WallpaperAdjustment.neutralKelvin, y: 0), forKey: "inputNeutral")
            temp.setValue(CIVector(x: value.kelvin, y: 0), forKey: "inputTargetNeutral")
            filters.append(temp)
        }

        // 模糊：按像素缩放后平滑边缘
        if value.blur > 0,
           let blur = CIFilter(name: "CIGaussianBlur") {
            blur.setDefaults()
            blur.name = "wallpaperBlur"
            blur.setValue(NSNumber(value: value.blur), forKey: "inputRadius")
            filters.append(blur)
        }

        layer.filters = filters.isEmpty ? nil : filters
    }

    static func apply(_ adjustment: WallpaperAdjustment, to layers: [CALayer]) {
        for layer in layers { apply(adjustment, to: layer) }
    }
}
