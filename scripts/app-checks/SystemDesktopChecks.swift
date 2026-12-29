import AppKit
import ImageIO

@MainActor
extension AppChecks {
    static func checkSystemDesktop(items: [Wallpaper], root: URL) async throws {
        let data = root.appendingPathComponent("DesktopState")
        let snapshot = data.appendingPathComponent("originalDesktop.json")
        let original = root.appendingPathComponent("original.png")
        let secondary = root.appendingPathComponent("other.png")
        let manuallyChanged = root.appendingPathComponent("user.png")
        for url in [original, secondary, manuallyChanged] {
            try FileManager.default.copyItem(at: items[0].url, to: url)
        }
        func tinyDisplay(_ id: String, x: CGFloat) -> DisplayInfo {
            let rect = CGRect(x: x, y: 0, width: 128, height: 72)
            return DisplayInfo(id: id, name: id, frame: rect, visibleFrame: rect, pixelWidth: 128,
                               pixelHeight: 72, scale: 1, isMain: id == "a")
        }
        let a = tinyDisplay("a", x: 0), b = tinyDisplay("b", x: -128)
        var online = [a]
        var actual = ["a": original, "b": secondary]
        var writes = 0
        var failed = false
        var simulateError = false
        var clipping: [String: Bool] = ["a": false, "b": false]
        let client = DesktopImageClient(displays: { online }, current: { actual[$0] }, options: { id in
            [.allowClipping: NSNumber(value: clipping[id] ?? false)]
        }, set: { url, id, options in
            if simulateError { throw CocoaError(.fileWriteNoPermission) }
            writes += 1
            actual[id] = url
            clipping[id] = (options[.allowClipping] as? NSNumber)?.boolValue
        })
        let manager = SystemDesktopManager(rootURL: data, client: client)
        manager.onFailure = { failed = true }
        var plan = WallpaperWindowManager.Plan()
        plan.perScreen = ["a": items[0]]
        manager.sync(plan: plan)
        await manager.pendingSync?.value
        check(actual["a"] == items[0].url && FileManager.default.fileExists(atPath: snapshot.path), "接管系统桌面前成功保存原壁纸")
        manager.sync(plan: plan)
        check(writes == 1 && manager.pendingSync == nil, "相同桌面计划不重复写系统设置")
        online = [a,b]
        plan.perScreen["b"] = items[1]
        manager.sync(plan: plan)
        await manager.pendingSync?.value
        check(actual["b"] == items[1].url && writes == 2, "新增显示器单独接管，不重复写入主屏")
        plan.perScreen["a"]?.fileModifiedAt = Date(timeIntervalSince1970: 2024)
        manager.sync(plan: plan)
        await manager.pendingSync?.value
        check(writes == 3, "原地替换图片只更新受影响的那一屏")
        plan.mode = .custom
        plan.perScreen["b"] = nil
        manager.sync(plan: plan)
        await manager.pendingSync?.value
        check(writes == 4 && actual["b"] == secondary && actual["a"] == items[0].url, "释放独立副屏时还原副屏，不改变主屏")
        plan.perScreen["b"] = items[2]
        plan.fillMode = .fit
        manager.sync(plan: plan)
        await manager.pendingSync?.value
        check(clipping["a"] == false && clipping["b"] == false, "系统壁纸与适应模式保持一致")
        online = [a]
        manager.restoreOriginal()
        check(actual["a"] == original && FileManager.default.fileExists(atPath: snapshot.path), "退出接管后离线屏幕保留恢复记录")
        online = [a,b]
        manager.restoreOriginal()
        check(actual["b"] == secondary && !FileManager.default.fileExists(atPath: snapshot.path), "副屏重新连接时仍能恢复")
        plan.mode = .extend
        plan.perScreen = [:]
        plan.spanWallpaper = items[1]
        manager.sync(plan: plan)
        await manager.pendingSync?.value
        let firstCrop = actual["a"]!
        let crop = ThumbnailProvider.downsampledImage(url: firstCrop, maxPixel: 512)
        check(firstCrop.lastPathComponent.hasPrefix("span-") && firstCrop != actual["b"] && crop?.width == 128 && crop?.height == 72, "负坐标布局跨屏按每屏实际像素生成裁切")
        plan.spanWallpaper?.fileModifiedAt = Date(timeIntervalSince1970: 5678)
        manager.sync(plan: plan)
        await manager.pendingSync?.value
        check(firstCrop != actual["a"], "跨屏缓存包含文件版本")
        plan.spanWallpaper = nil
        plan.collageWallpapers = Array(items.prefix(4))
        manager.sync(plan: plan)
        await manager.pendingSync?.value
        check(actual["a"]?.lastPathComponent.hasPrefix("collage-") == true && actual["b"] == actual["a"], "退出后保留真实拼贴，同分辨率复用合成图")
        plan.collageWallpapers = []
        plan.mode = .custom
        var video = items[4]
        video.kind = .video
        video.url = root.appendingPathComponent("first.mov")
        plan.perScreen = ["a": video]
        manager.sync(plan: plan)
        await manager.pendingSync?.value
        let still = actual["a"]!
        check(still.pathExtension == "jpg" && still.lastPathComponent.hasPrefix(video.id.uuidString), "视频桌面使用异步生成的静态帧")
        manager.stillFrameOffset = 0
        manager.sync(plan: plan)
        await manager.pendingSync?.value
        check(actual["a"] != still, "修改封面时间立即更新系统壁纸")
        manager.applyLockOverride(wallpaper: items[5])
        await manager.pendingSync?.value
        check(actual["a"] == items[5].url && actual["b"] == secondary, "锁屏覆盖仅影响已接管的显示器")
        manager.clearLockOverride(plan: plan)
        await manager.pendingSync?.value
        check(!manager.hasLockOverride && actual["a"]?.pathExtension == "jpg", "解锁后恢复当前计划")
        manager.applyLockOverride(wallpaper: video)
        plan.perScreen["a"] = items[6]
        manager.clearLockOverride(plan: plan)
        await manager.pendingSync?.value
        check(actual["a"] == items[6].url && !failed, "迟到的锁屏抽帧不会覆盖新桌面")
        actual["a"] = manuallyChanged
        manager.restoreOriginal()
        check(actual["a"] == manuallyChanged, "恢复时不覆盖用户手动更换的系统桌面")
        simulateError = true
        manager.sync(plan: plan)
        await manager.pendingSync?.value
        check(failed && actual["a"] == manuallyChanged, "系统接口写入失败时保留原桌面并上报")
        simulateError = false
        manager.sync(plan: plan)
        await manager.pendingSync?.value
        check(actual["a"] == items[6].url, "写入失败后允许按同一计划重试")
        manager.restoreOriginal()
        let broken = Data("broken".utf8)
        try broken.write(to: snapshot)
        failed = false
        manager.sync(plan: plan)
        await manager.pendingSync?.value
        check(failed && actual["a"] == manuallyChanged && (try? Data(contentsOf: snapshot)) == broken, "原始桌面记录损坏时不接管、不覆盖记录")
    }
}
