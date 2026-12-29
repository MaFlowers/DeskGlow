import AppKit
import AVFoundation
import ScreenSaver

@MainActor
extension AppChecks {
    static func checkScreenSaver(image: URL, movie: URL, root: URL) async throws {
        let folder = root.appendingPathComponent("Saver/Library", isDirectory: true)
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let first = folder.appendingPathComponent("2.png")
        let last = folder.appendingPathComponent("10.mov")
        try fm.copyItem(at: image, to: folder.appendingPathComponent("0.png"))
        try fm.copyItem(at: image, to: first)
        try fm.copyItem(at: movie, to: last)
        try fm.createSymbolicLink(at: folder.appendingPathComponent("1-link.png"), withDestinationURL: image)
        try Data("broken".utf8).write(to: folder.appendingPathComponent("1.png"))
        let state = PersistedState(excludedSources: [.library(relativePath: "0.png")])
        try JSONEncoder().encode(state).write(to: folder.deletingLastPathComponent().appendingPathComponent("state.json"))
        guard let view = DeskGlowScreenSaverView(frame: NSRect(x: 0, y: 0, width: 300, height: 180), isPreview: true) else {
            check(false, "屏保能初始化")
            return
        }
        check(NSStringFromClass(type(of: view)) == "DeskGlowScreenSaverView", "屏保入口与 Info.plist 一致")
        view.libraryURL = folder
        view.startAnimation()
        defer { view.stopAnimation() }
        let startsAtFirst = await waitFor { view.displayedURL?.standardizedFileURL.path == first.standardizedFileURL.path }
        let layer = view.layer?.sublayers?.compactMap { $0 as? AVPlayerLayer }.first
        check(startsAtFirst && layer?.isHidden == true, "屏保从第一张有效图片开始，跳过隐藏、损坏及链接文件")
        view.animateOneFrame()
        let nextVideo = await waitFor { view.displayedURL?.standardizedFileURL.path == last.standardizedFileURL.path && (layer?.player?.rate ?? 0) > 0 }
        check(nextVideo && layer?.isHidden == false && layer?.player?.isMuted == true, "屏保轮换到静音视频")
        view.animateOneFrame()
        let wraps = await waitFor { view.displayedURL?.standardizedFileURL.path == first.standardizedFileURL.path }
        check(wraps && layer?.player == nil && layer?.isHidden == true, "切回图片后释放播放器，视频层不遮挡图片")
        view.animateOneFrame()
        view.stopAnimation()
        try? await Task.sleep(nanoseconds: 80_000_000)
        check(!view.isAnimating && view.displayedURL == nil && layer?.player == nil, "停止屏保后异步请求不会重启播放")
        view.startAnimation()
        let restarted = await waitFor { view.displayedURL?.standardizedFileURL.path == first.standardizedFileURL.path }
        check(restarted, "屏保可重复启动")
    }
}
