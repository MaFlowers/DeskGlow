import AppKit
import AVFoundation
import CoreVideo

@MainActor
extension AppChecks {
    /// 生成一秒多的无声色块，使用系统编解码器，测试代码无需访问用户媒体。
    static func makeTestMovie(in url: URL, tint: UInt8) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 128, AVVideoHeightKey: 72
        ])
        let buffers = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: 128, kCVPixelBufferHeightKey as String: 72
        ])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
        guard let pool = buffers.pixelBufferPool else { throw CocoaError(.fileWriteUnknown) }
        for i in 0..<36 {
            let ready = await waitFor { input.isReadyForMoreMediaData }
            var buffer: CVPixelBuffer?
            guard ready, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess,
                  let buffer else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
            CVPixelBufferLockBaseAddress(buffer, [])
            let bytes = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self)
            for y in 0..<72 {
                for x in 0..<128 {
                    let j = y * CVPixelBufferGetBytesPerRow(buffer) + x * 4
                    bytes[j] = tint
                    bytes[j+1] = UInt8(i * 6)
                    bytes[j+2] = 255 - tint
                    bytes[j+3] = 255
                }
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            guard buffers.append(buffer, withPresentationTime: CMTime(value: Int64(i), timescale: 24)) else {
                throw writer.error ?? CocoaError(.fileWriteUnknown)
            }
        }
        input.markAsFinished()
        await writer.finishWriting()
        if let error = writer.error { throw error }
    }

    static func waitFor(timeout: TimeInterval = 4, _ ready: @MainActor () -> Bool) async -> Bool {
        let until = ProcessInfo.processInfo.systemUptime + timeout
        while !ready(), ProcessInfo.processInfo.systemUptime < until {
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return ready()
    }

    static func checkRendering(_ state: AppState, items: [Wallpaper], root: URL) async throws {
        let bounds = CGRect(x: 0, y: 0, width: 1280, height: 720)
        let left = WallpaperView.fillFrame(in: bounds, image: CGSize(width: 2600, height: 720), focus: .left, inset: 26)
        let right = WallpaperView.fillFrame(in: bounds, image: CGSize(width: 2600, height: 720), focus: .right, inset: 26)
        check(left.minX == -26 && abs(right.maxX - 1306) < 0.001, "宽图按实际裁切范围定位焦点")
        check(left.contains(bounds.insetBy(dx: -26, dy: -26)) && right.contains(bounds.insetBy(dx: -26, dy: -26)), "强视差边缘不会露黑")
        check(WallpaperView.fillFrame(in: bounds, image: bounds.size, focus: .center, inset: 0) == bounds, "关闭视差不放大匹配分辨率的壁纸")
        let decoder = DesktopImageDecoder.shared
        let result = await decoder.decode(url: items[1].url, maxPixel: 8)
        check(result?.cgImage?.width == 8 && result?.cgImage?.height == 4, "后台解码按目标像素下采样")
        let absentURL = root.appendingPathComponent("absent.jpg")
        let absent = await decoder.decode(url: absentURL, maxPixel: 200)
        check(absent?.failure == .missing, "缺失文件返回明确原因")
        state.thumbnails.request(items[0])
        let loaded = await waitFor { state.thumbnails.image(for: items[0].id) != nil }
        check(loaded, "缩略图请求完成并写入内存缓存")
        state.thumbnails.removeAll(clearDisk: true)
        check(state.thumbnails.image(for: items[0].id) == nil, "清理缓存立即释放内存条目")

        let manager = WallpaperWindowManager(displaysWindows: false)
        let screens = NSScreen.screens
        if let first = screens.first {
            let id = DisplayInfo.screenID(for: first)
            var plan = WallpaperWindowManager.Plan()
            for image in items {
                plan.perScreen = [id: image]
                manager.apply(plan, paused: true)
            }
            await manager.slots[id]?.pendingLoad?.value
            check(manager.slots[id]?.wallpaper?.id == items.last?.id && manager.slots[id]?.window == nil, "连续切换仅显示最后一张，不创建任何真实桌面窗口")
            let prior = manager.slots[id]?.renderKey
            var updated = items.last!
            updated.fileModifiedAt = Date(timeIntervalSince1970: 12345)
            plan.perScreen[id] = updated
            manager.apply(plan, paused: true)
            await manager.slots[id]?.pendingLoad?.value
            check(prior != manager.slots[id]?.renderKey, "同名同尺寸文件替换会更新渲染键")
            plan.perScreen[id] = items[0]
            manager.apply(plan, paused: true)
            manager.apply(.init(), paused: true)
            check(manager.slots[id]?.pendingLoad == nil && manager.slots[id]?.wallpaper == nil, "清屏取消进行中的图片加载")
            manager.clearAll()
        }

        let a = root.appendingPathComponent("first.mov")
        let b = root.appendingPathComponent("second.mov")
        try await makeTestMovie(in: a, tint: 30)
        try await makeTestMovie(in: b, tint: 220)
        let frame = await ThumbnailProvider.videoFrame(url: a, maxPixel: 80, atSeconds: 95)
        check(frame?.width == 80 && frame?.height == 45, "短视频和越界封面时间可正常提取")
        let video = VideoLoopView(frame: bounds)
        video.setAudio(enabled: false, volume: 0)
        video.setPlayback(true)
        video.setLoopConfiguration(start: nil, end: nil, transitionEnabled: true, transitionDuration: 0.32)
        video.loadPlaylist(urls: [a, b])
        let advanced = await waitFor(timeout: 6) { video.playingURL == b }
        check(advanced, "真实视频播放列表在叠化后进入第二段")
        video.setPlayback(false)
        let position = video.currentSeconds
        video.setLoopConfiguration(start: nil, end: nil, transitionEnabled: true, transitionDuration: 0.6)
        check(position > 0.1 && abs(video.currentSeconds - position) < 0.09, "仅调叠化时长不会从头播放")
        check(video.playingRate == 0, "视频可立即暂停")
        video.setRate(1.5)
        video.setPlayback(true)
        let resumed = await waitFor { abs(video.playingRate - 1.5) < 0.01 }
        check(resumed, "恢复后保留设定的倍速")
        let wrapped = await waitFor { video.playingURL == a }
        check(wrapped && advanced, "列表播完会循环回第一段")
        video.setLoopConfiguration(start: 0.32, end: 0.82, transitionEnabled: false, transitionDuration: 0.4)
        video.loadPlaylist(urls: [a, b])
        let custom = await waitFor { video.playingURL == b && video.currentSeconds >= 0.3 && video.currentSeconds <= 0.88 }
        check(custom, "指定区间硬切也能推进视频列表")
        video.unload()
        check(video.playingURL == nil && video.playingRate == 0, "卸载视频清理播放状态")
        if let screen = NSScreen.screens.first, let display = DisplayInfo.current().first {
            let id = DisplayInfo.screenID(for: screen)
            var one = items[0], two = items[1]
            one.url = a
            two.url = b
            one.kind = .video
            two.kind = .video
            let playerState = AppState(library: WallpaperLibrary(rootURL: root.appendingPathComponent("Playlist")))
            playerState.wallpapers = [one, two]
            playerState.currentWallpaperID = one.id
            playerState.videoPlaylistEnabled = true
            playerState.displays = [display]
            var plan = WallpaperWindowManager.Plan()
            plan.mode = .custom
            plan.perScreen[id] = one
            plan.videoPlaylist = [one, two]
            plan.videoLoopTransitionDuration = 0.3
            manager.onPlaylistAdvance = { displayID, itemID in
                playerState.videoDidAdvance(displayID: displayID, id: itemID)
            }
            manager.apply(plan, paused: false)
            let updated = await waitFor { playerState.featuredWallpaper?.id == two.id }
            manager.setPaused(true)
            check(updated && manager.playingVideoIDs[id] == two.id && playerState.isUsing(two.id), "视频列表切段后更新正在使用的缩略图与名称")
            check(playerState.currentWallpaperID == one.id && playerState.currentDesktopPlan().perScreen[id]?.id == two.id,
                  "退出使用当前视频封面，保留列表起点")
            check(playerState.usageTrackingIDs == [two.id], "切段后统计实际在播的视频")
            manager.clearAll()
            check(manager.playingVideoIDs.isEmpty, "结束播放清空临时进度")
            playerState.setCollage(enabled: true)
            check(playerState.collageWallpaperIDs == [one.id, two.id], "纯视频图库拼贴使用封面")
            playerState.setCollageItem(nil, at: 1)
            playerState.setCollageItem(nil, at: 0)
            check(playerState.collageWallpaperIDs.isEmpty && !playerState.collageEnabled, "移除最后一个拼贴槽位可退出拼贴")
        }
        try await checkScreenSaver(image: items[0].url, movie: a, root: root)
        let events = root.appendingPathComponent("Watched")
        let nested = events.appendingPathComponent("first/second")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        let watcher = FileTreeWatcher()
        var observed = false
        watcher.watch([events]) { observed = true }
        let copy = Process()
        copy.executableURL = URL(fileURLWithPath: "/bin/cp")
        copy.arguments = [items[0].url.path, nested.appendingPathComponent("copied.png").path]
        try copy.run()
        let detected = await waitFor { observed }
        watcher.stop()
        check(detected, "文件夹监控可检测其他进程写入的深层文件")
    }
}
