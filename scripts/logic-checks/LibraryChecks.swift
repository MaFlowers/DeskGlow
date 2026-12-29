import Foundation
import AppKit

/// 在独立目录中覆盖真实文件、目录、重名、换图和恢复路径，绝不使用用户图库。
func checkLibraryFiles() async throws {
    print("== 本地图库与订阅 ==")
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent("deskglow-files-" + UUID().uuidString).resolvingSymlinksInPath()
    defer { try? fm.removeItem(at: root) }
    let library = WallpaperLibrary(rootURL: root.appendingPathComponent("DeskGlow"))
    library.ensureDirectories()

    func fixture(width: Int, red: UInt8) throws -> Data {
        guard let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: 8, bitsPerSample: 8,
                                             samplesPerPixel: 3, hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB,
                                             bytesPerRow: 0, bitsPerPixel: 0), let bytes = image.bitmapData else {
            throw CocoaError(.fileWriteUnknown)
        }
        memset(bytes, Int32(red), image.bytesPerRow * image.pixelsHigh)
        guard let data = image.representation(using: .bmp, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        return data
    }
    let src = root.appendingPathComponent("source")
    let sub = root.appendingPathComponent("subscription")
    try fm.createDirectory(at: src, withIntermediateDirectories: true)
    try fm.createDirectory(at: sub, withIntermediateDirectories: true)
    let first = src.appendingPathComponent("同名 1.bmp")
    let second = sub.appendingPathComponent("同名 1.bmp")
    let a = try fixture(width: 12, red: 0x10)
    let b = try fixture(width: 12, red: 0x90)
    try a.write(to: first)
    try b.write(to: second)
    check(a != b && a.count == b.count, "测试图确实同名、同大小、不同内容")
    let batch = library.importItems([first, second, second, first])
    check(batch.copied.count == 2 && batch.renamed == 1 && batch.duplicates == 2, "同大小不同内容均导入，同内容重复导入不生成额外副本")
    check(library.importItems([URL(fileURLWithPath: "/")]).failed == 1, "不会递归导入文件系统根目录")
    let alias = root.appendingPathComponent("alias")
    try fm.createSymbolicLink(at: alias, withDestinationURL: library.cacheURL)
    let candidates = ["/", "../relative", "/bad\0path", library.rootURL.path, library.libraryURL.path, alias.path, sub.path, sub.path + "/."]
    let valid = library.normalizedSubscriptions(candidates.map { FolderSubscription(path: $0) })
    check(valid.count == 1 && valid.first?.path == sub.standardizedFileURL.path, "配置订阅排除根目录、相对路径、重复项和图库缓存别名")
    let firstScan = await library.scan(existing: [], subscriptions: [])
    check(firstScan.items.count == 2, "读取导入后的真实 BMP 图库")
    guard var item = firstScan.items.first(where: { $0.name == "同名 1" }) else { throw CocoaError(.fileNoSuchFile) }
    item.tags = ["夜景"]
    item.rating = 4
    item.note = "keep"
    item.dominantColorHex = "#FFAABB"
    try fixture(width: 24, red: 0x20).write(to: item.url, options: .atomic)
    let changed = await library.scan(existing: [item], subscriptions: [])
    let replacement = changed.items.first { $0.id == item.id }
    check(replacement?.pixelWidth == 24 && replacement?.dominantColorHex == nil, "替换原图后重新探测分辨率并丢弃旧主色")
    check(replacement?.tags == item.tags && replacement?.rating == 4 && replacement?.note == "keep", "替换原图后保留用户编辑")
    let staged = try library.stageRemoval(item)
    check(!fm.fileExists(atPath: item.url.path) && fm.fileExists(atPath: staged.url.path), "先可靠暂存，再从库中移除")
    try b.write(to: item.url)
    let restored = try library.restore(staged, for: item)
    check(restored.url != item.url && (try? Data(contentsOf: item.url)) == b && fm.fileExists(atPath: restored.url.path), "撤销不覆盖移除后出现的新文件")
    var unsafe = item
    unsafe.url = first
    check(library.managedFile(for: unsafe) == nil, "库内记录不能改动其他目录的文件")
    check(library.localURL(for: .library(relativePath: "../outside.jpg")) == nil, "拒绝越界相对路径")
    let link = library.libraryURL.appendingPathComponent("link")
    try fm.createSymbolicLink(at: link, withDestinationURL: src)
    unsafe.url = link.appendingPathComponent(first.lastPathComponent)
    unsafe.source = .library(relativePath: "link/" + first.lastPathComponent)
    check(library.managedFile(for: unsafe) == nil, "库内符号链接不能改动外部原图")
    let subscription = FolderSubscription(path: sub.path)
    let synced = await library.scan(existing: [], subscriptions: [subscription], includeLibrary: false)
    guard let external = synced.items.first else { throw CocoaError(.fileReadUnknown) }
    check(synced.items.count == 1 && library.managedFile(for: external) == nil, "订阅只引用外部文件")
    let hidden = await library.scan(existing: [external], subscriptions: [subscription], excluded: [external.source], includeLibrary: false)
    check(hidden.items.isEmpty, "移除引用后不会在下次同步立即重现")
    let unsubscribed = await library.scan(existing: [external], subscriptions: [], includeLibrary: false)
    check(unsubscribed.items.isEmpty && fm.fileExists(atPath: second.path), "移除最后一个订阅也更新图库且不删除外部文件")
    try fm.moveItem(at: sub, to: root.appendingPathComponent("offline"))
    let unavailable = await library.scan(existing: [external], subscriptions: [subscription], includeLibrary: false)
    check(unavailable.items == [external] && unavailable.syncedFolders.isEmpty, "未挂载的订阅保留原记录，不虚报同步时间")
    try fm.createDirectory(at: sub, withIntermediateDirectories: true)
    let emptied = await library.scan(existing: [external], subscriptions: [subscription], includeLibrary: false)
    check(emptied.items.isEmpty && emptied.syncedFolders == [subscription.id], "真正清空的订阅能够同步删除")
    check((try? Data(contentsOf: first)) == a, "所有操作完成后源文件字节保持不变")
}
