import AppKit
import Combine
import Foundation

@MainActor
extension AppChecks {
    static func checkLargeLibrary(root: URL) {
        let directory = root.appendingPathComponent("Large")
        let state = AppState(library: WallpaperLibrary(rootURL: directory))
        let items = (0..<5000).map { n in
            Wallpaper(id: UUID(), name: "Photo \(n)", url: directory.appendingPathComponent("photo-\(n).jpg"),
                      kind: .image, source: .library(relativePath: "photo-\(n).jpg"), pixelWidth: 3840,
                      pixelHeight: 2160, fileSize: Int64(400_000 + n), duration: nil, folderName: "Photos",
                      folderPath: nil, dateAdded: Date())
        }
        state.wallpapers = items
        let ids = items.map(\.id)
        var changes = 0
        let listener = state.$wallpapers.dropFirst().sink { _ in changes += 1 }
        defer { listener.cancel() }
        state.setRating(5, for: ids)
        check(changes == 1 && state.catalog.byID.count == 5000, "5000 张批量评分仅发布一次变更")
        state.setRating(5, for: ids)
        check(changes == 1, "相同评分不触发冗余刷新")
        state.updateTags(["blue", "night"], adding: true, to: Set(ids))
        check(changes == 2 && state.catalog.tagCounts["blue"] == 5000, "5000 张批量标签仅发布一次变更")
        let result = state.filteredWallpapers(query: "Blue NIGHT 4999")
        check(result.count == 1 && result.first?.id == items.last?.id, "大图库中的多词搜索结果正确")
        let list = state.createPlaylist(named: "Large")
        check(state.addToPlaylist(ids, playlistID: list.id) == 5000 && state.playlists.first?.wallpaperIDs == ids, "批量加入保持 5000 张壁纸顺序")
        state.removeFromLibrary(items.enumerated().compactMap { $0.offset.isMultiple(of: 2) ? $0.element : nil }, deleteFiles: false)
        check(state.wallpapers.count == 2500 && state.playlists.first?.wallpaperIDs.count == 2500, "大批量移除同步更新列表")
        state.performToastAction()
        check(state.wallpapers.map(\.id) == ids && state.playlists.first?.wallpaperIDs == ids && state.excludedSources.isEmpty,
              "撤销 2500 项交错移除精确还原图库和列表顺序")
    }

    static func checkConfiguration(_ state: AppState, items: [Wallpaper], root: URL) async throws {
        let initial = state.snapshot()
        let bad = root.appendingPathComponent("unrelated.json")
        try Data(#"{"unrelated":123}"#.utf8).write(to: bad)
        check(!state.importConfiguration(from: bad) && state.wallpapers == initial.wallpapers, "无关 JSON 不会覆盖配置")
        let unsupported = AppState.ConfigBundle(formatVersion: 999, state: initial)
        try JSONEncoder().encode(unsupported).write(to: bad)
        check(!state.importConfiguration(from: bad) && state.wallpapers == initial.wallpapers, "拒绝不支持的配置版本")
        var replacement = initial
        replacement.favorites = [items[10].id]
        replacement.playlists = []
        let newURL = root.appendingPathComponent("import.json")
        try JSONEncoder().encode(AppState.ConfigBundle(state: replacement)).write(to: newURL)
        check(state.importConfiguration(from: newURL), "导入有效配置")
        await state.libraryTask?.value
        check(state.favorites == [items[10].id] && state.playlists.isEmpty, "导入后异步核对保留新配置")
        guard let backup = state.configurationBackups().first(where: { $0.lastPathComponent.hasPrefix("state-import-") }) else {
            check(false, "操作前备份存在")
            return
        }
        check(state.restoreConfiguration(from: backup), "可读回导入前自动备份")
        await state.libraryTask?.value
        check(state.favorites == initial.favorites && state.playlists == initial.playlists, "恢复后列表和收藏与导入前一致")
        let previous = state.nextHotKey
        state.setNextHotKey(.previousDefault)
        check(state.nextHotKey == previous && state.toastKind == .warning, "重复快捷键不会覆盖原组合")
        state.setNextHotKey(.init(keyCode: 0, modifiers: 0))
        check(state.nextHotKey == previous, "普通无修饰键输入不会注册为全局组合")
        var performed = false
        state.scheduleToast("Undo", actionTitle: "Action") { performed = true }
        state.scheduleToast("Updated")
        check(state.toastMessage == "Undo" && state.toastAction != nil, "后台提示不挤掉可撤销操作")
        state.performToastAction()
        check(performed && state.toastAction == nil, "撤销动作执行后释放")
    }
}
