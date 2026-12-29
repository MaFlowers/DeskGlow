#!/usr/bin/env swift
// 生成 1024x1024 应用图标并转换为 .icns（在 macOS 上运行）
import AppKit
import Foundation

let outputPath = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : FileManager.default.currentDirectoryPath + "/Resources/AppIcon.icns"

let size: CGFloat = 1024

func makeIconImage() -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()

    guard let context = NSGraphicsContext.current?.cgContext else {
        image.unlockFocus()
        return image
    }

    let inset: CGFloat = 100
    let rect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let corner = rect.width * 0.225
    let path = CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)

    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -16), blur: 34, color: NSColor.black.withAlphaComponent(0.28).cgColor)
    context.addPath(path)
    context.setFillColor(NSColor.black.cgColor)
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(path)
    context.clip()

    let colors = [
        NSColor(calibratedRed: 0.34, green: 0.42, blue: 0.99, alpha: 1).cgColor,
        NSColor(calibratedRed: 0.60, green: 0.30, blue: 0.96, alpha: 1).cgColor,
        NSColor(calibratedRed: 0.99, green: 0.44, blue: 0.58, alpha: 1).cgColor
    ] as CFArray
    let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.55, 1])!
    context.drawLinearGradient(
        gradient,
        start: CGPoint(x: rect.minX, y: rect.maxY),
        end: CGPoint(x: rect.maxX, y: rect.minY),
        options: []
    )

    // 柔和光晕
    let glowColors = [
        NSColor.white.withAlphaComponent(0.32).cgColor,
        NSColor.white.withAlphaComponent(0.0).cgColor
    ] as CFArray
    let glow = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: glowColors, locations: [0, 1])!
    context.drawRadialGradient(
        glow,
        startCenter: CGPoint(x: rect.minX + rect.width * 0.26, y: rect.maxY - rect.height * 0.22),
        startRadius: 0,
        endCenter: CGPoint(x: rect.minX + rect.width * 0.26, y: rect.maxY - rect.height * 0.22),
        endRadius: rect.width * 0.62,
        options: []
    )

    // 叠放的相框
    let backFrame = CGRect(x: rect.minX + rect.width * 0.20, y: rect.minY + rect.height * 0.24, width: rect.width * 0.50, height: rect.height * 0.38)
    let frontFrame = CGRect(x: rect.minX + rect.width * 0.32, y: rect.minY + rect.height * 0.34, width: rect.width * 0.50, height: rect.height * 0.38)

    context.setFillColor(NSColor.white.withAlphaComponent(0.32).cgColor)
    context.addPath(CGPath(roundedRect: backFrame, cornerWidth: 34, cornerHeight: 34, transform: nil))
    context.fillPath()

    context.setFillColor(NSColor.white.withAlphaComponent(0.95).cgColor)
    context.addPath(CGPath(roundedRect: frontFrame, cornerWidth: 34, cornerHeight: 34, transform: nil))
    context.fillPath()

    // 相框内的山与太阳
    context.saveGState()
    context.addPath(CGPath(roundedRect: frontFrame.insetBy(dx: 22, dy: 22), cornerWidth: 20, cornerHeight: 20, transform: nil))
    context.clip()

    let inner = frontFrame.insetBy(dx: 22, dy: 22)
    let skyColors = [
        NSColor(calibratedRed: 0.42, green: 0.50, blue: 1.0, alpha: 1).cgColor,
        NSColor(calibratedRed: 0.98, green: 0.56, blue: 0.66, alpha: 1).cgColor
    ] as CFArray
    let sky = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: skyColors, locations: [0, 1])!
    context.drawLinearGradient(sky, start: CGPoint(x: inner.midX, y: inner.maxY), end: CGPoint(x: inner.midX, y: inner.minY), options: [])

    context.setFillColor(NSColor.white.withAlphaComponent(0.92).cgColor)
    context.fillEllipse(in: CGRect(x: inner.minX + inner.width * 0.58, y: inner.maxY - inner.height * 0.40, width: inner.width * 0.20, height: inner.width * 0.20))

    context.setFillColor(NSColor(calibratedRed: 0.30, green: 0.24, blue: 0.72, alpha: 0.88).cgColor)
    context.beginPath()
    context.move(to: CGPoint(x: inner.minX, y: inner.minY))
    context.addLine(to: CGPoint(x: inner.minX + inner.width * 0.38, y: inner.minY + inner.height * 0.56))
    context.addLine(to: CGPoint(x: inner.minX + inner.width * 0.62, y: inner.minY + inner.height * 0.30))
    context.addLine(to: CGPoint(x: inner.maxX, y: inner.minY + inner.height * 0.62))
    context.addLine(to: CGPoint(x: inner.maxX, y: inner.minY))
    context.closePath()
    context.fillPath()

    context.restoreGState()
    context.restoreGState()

    image.unlockFocus()
    return image
}

func pngData(from image: NSImage, pixels: Int) -> Data? {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixels,
        pixelsHigh: pixels,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }
    rep.size = NSSize(width: pixels, height: pixels)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

let image = makeIconImage()
let fileManager = FileManager.default
let iconsetURL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("DeskGlow-\(UUID().uuidString).iconset")
try fileManager.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

let specs: [(name: String, pixels: Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for spec in specs {
    guard let data = pngData(from: image, pixels: spec.pixels) else { continue }
    try data.write(to: iconsetURL.appendingPathComponent(spec.name))
}

let outputURL = URL(fileURLWithPath: outputPath)
try? fileManager.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)

let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["-c", "icns", iconsetURL.path, "-o", outputURL.path]
try process.run()
process.waitUntilExit()
try? fileManager.removeItem(at: iconsetURL)

if process.terminationStatus != 0 {
    FileHandle.standardError.write("iconutil 执行失败\n".data(using: .utf8)!)
    exit(1)
}
print("图标已生成：\(outputPath)")
