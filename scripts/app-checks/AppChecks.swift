import AppKit
import Foundation

@main
@MainActor
enum AppChecks {
    private static var failures = 0
    private static var checks = 0

    static func check(_ value: @autoclosure () -> Bool, _ title: String) {
        checks += 1
        if value() {
            print("  ✓ \(title)")
        } else {
            failures += 1
            print("  ✗ \(title)")
        }
    }

    static func main() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("DeskGlowAppTests-\(UUID().uuidString)").resolvingSymlinksInPath()
        defer { try? FileManager.default.removeItem(at: root) }
        let state = AppState(library: WallpaperLibrary(rootURL: root.appendingPathComponent("Data")))
        state.applyStateFields(PersistedState())
        check(!state.isRunning, "测试进程不激活系统集成")
        state.powerSourceDidChange(onBattery: true)
        check(state.shouldPausePlayback && state.isOnBattery, "切换至电池时暂停")
        state.powerSourceDidChange(onBattery: false)
        check(!state.shouldPausePlayback && !state.isOnBattery, "接通电源时恢复")
        state.isManuallyPaused = true
        state.powerSourceDidChange(onBattery: true)
        state.powerSourceDidChange(onBattery: false)
        check(state.shouldPausePlayback, "接通电源不清除手动暂停")
        state.isManuallyPaused = false
        let params = AppDelegate.deepLinkParameters(URL(string: "deskglow://apply?id=&name=a&name=b&id=42")!)
        check(params["name"] == "a" && params["id"] == "42", "重复 URL 参数使用首个有效值")
        let subscription = root.appendingPathComponent("Subscription")
        try FileManager.default.createDirectory(at: subscription, withIntermediateDirectories: true)
        let source = root.appendingPathComponent("Samples")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        let urls = (0..<12).map { source.appendingPathComponent("sample-\($0).png") }
        let bmp = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 12, pixelsHigh: 6, bitsPerSample: 8,
                                    samplesPerPixel: 3, hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB,
                                    bytesPerRow: 0, bitsPerPixel: 0)!
        memset(bmp.bitmapData!, 0x48, bmp.bytesPerRow * bmp.pixelsHigh)
        let data = bmp.representation(using: .png, properties: [:])!
        for file in urls { try data.write(to: file) }
        let externalFile = subscription.appendingPathComponent("external.png")
        try data.write(to: externalFile)
        state.importURLs(Array(urls.prefix(5)))
        state.importURLs(Array(urls.suffix(7)))
        state.addFolderSubscription(subscription)
        await state.libraryTask?.value
        check(!state.isImporting && state.wallpapers.count == 13, "并发发起导入和订阅同步不会互相覆盖")
        guard let external = state.wallpapers.first(where: { $0.url.path == externalFile.path }) else {
            throw CocoaError(.fileNoSuchFile)
        }
        state.renameWallpaper(external, to: "Alias")
        check(FileManager.default.fileExists(atPath: externalFile.path) && state.wallpaper(id: external.id)?.name == "Alias", "重命名订阅壁纸只修改显示名称")
        state.removeFromLibrary(external)
        state.rescanLibrary()
        await state.libraryTask?.value
        check(state.wallpapers.count == 12 && (try? Data(contentsOf: externalFile)) == data, "订阅记录移除后重扫不反弹、不改原图")
        state.performToastAction()
        check(state.wallpaper(id: external.id)?.name == "Alias", "撤销恢复了外部引用")
        state.removeFolderSubscription(state.folderSubscriptions[0].id)
        await state.libraryTask?.value
        check(state.wallpapers.count == 12, "取消最后一个订阅也会同步")
        let items = state.wallpapers
        let ids = items.map(\.id)
        state.favorites = [ids[0], ids[3]]
        state.currentWallpaperID = ids[3]
        state.playlists = [Playlist(name: "A", wallpaperIDs: ids)]
        state.scheduleWallpapers = [.night: ids[0]]
        state.recentWallpaperIDs = [ids[3], ids[0], ids[1]]
        state.usageStats[ids[0]] = WallpaperUsage(count: 3, totalSeconds: 75)
        state.removeFromLibrary([items[0],items[3]])
        check(state.wallpapers.count == 10 && state.currentWallpaperID == nil && state.favorites.isEmpty, "批量移除会清理悬空引用")
        state.setPlaylistNote(state.playlists[0].id, note: "New")
        state.performToastAction()
        check(state.wallpapers.map(\.id) == ids && state.currentWallpaperID == ids[3] && state.favorites == [ids[0],ids[3]], "撤销批量移除保留原顺序、当前壁纸和收藏")
        check(state.playlists[0].wallpaperIDs == ids && state.playlists[0].note == "New", "撤销恢复列表位置并保留其他编辑")
        check(state.scheduleWallpapers[.night] == ids[0] && state.usageStats[ids[0]]?.count == 3, "撤销保留日程与统计")
        state.rescanLibrary()
        state.setRating(5, for: ids)
        await state.libraryTask?.value
        check(state.wallpapers.allSatisfy { $0.rating == 5 }, "扫描过程中批量评分不会丢失")
        state.updateTags(["Night","night","Deep"], adding: true, to: Set(ids))
        check(state.catalog.tagCounts["night"] == ids.count && state.catalog.tags.count == 2, "批量标签去重并生成准确计数")
        check(state.filteredWallpapers(query: "night\tSample-4", aspect: .highRated).map(\.id) == [ids[4]], "多个关键词和高分筛选组合")
        check(state.filteredWallpapers(filter: .recent).map(\.id) == state.recentWallpaperIDs, "最近使用视图顺序正确")
        state.updateTags(["deep"], adding: false, to: Set(ids))
        check(state.filteredWallpapers(query: "deep").isEmpty, "编辑后旧搜索结果失效")
        check(state.addToPlaylist(ids, playlistID: state.playlists[0].id) == 0, "批量加入不重复插入")
        try await checkConfiguration(state, items: items, root: root)
        checkLargeLibrary(root: root)
        checkPlayback(state, items: items)
        try await checkRendering(state, items: items, root: root)
        try await checkSystemDesktop(items: items, root: root)
        state.saveStateImmediately()
        if case .loaded(let saved) = state.stateStore.load() {
            check(saved.wallpapers.map(\.id) == ids && saved.favorites == state.favorites, "最终配置落盘一致")
        } else { check(false, "配置可以读回") }

        print("应用集成检查 \(checks - failures) / \(checks) 通过")
        if failures != 0 { exit(1) }
    }
}
