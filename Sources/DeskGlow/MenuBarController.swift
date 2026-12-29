import AppKit
import Combine
import SwiftUI

/// 菜单栏图标与弹出面板（NSStatusItem + NSPopover）。
/// 不使用 SwiftUI 的 MenuBarExtra(isInserted:)：那会让 App.body 观察 AppState 的 @Published 属性，
/// 在 macOS 26/27 上呈现 sheet 时触发 SwiftUI 场景图无限重建，主线程栈溢出。
@MainActor
final class MenuBarController: NSObject, NSPopoverDelegate {
    private let appState: AppState
    private let openMainWindow: (SidebarSection?) -> Void
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var cancellables = Set<AnyCancellable>()
    private var lastCloseDate = Date.distantPast

    init(appState: AppState, openMainWindow: @escaping (SidebarSection?) -> Void) {
        self.appState = appState
        self.openMainWindow = openMainWindow
        super.init()

        appState.$showInMenuBar
            .removeDuplicates()
            .sink { [weak self] visible in
                Task { @MainActor in
                    self?.updateVisibility(visible)
                }
            }
            .store(in: &cancellables)
        appState.$menuBarShowName
            .removeDuplicates()
            .sink { [weak self] _ in
                Task { @MainActor in
                    self?.refreshStatusItem()
                }
            }
            .store(in: &cancellables)
        appState.$menuBarShowThumbnail
            .removeDuplicates()
            .sink { [weak self] _ in
                Task { @MainActor in
                    self?.refreshStatusItem()
                }
            }
            .store(in: &cancellables)
        appState.thumbnails.changes
            .sink { [weak self] id in
                guard let self, self.appState.menuBarShowThumbnail,
                      id == nil || id == self.appState.featuredWallpaper?.id else { return }
                // 失败时保持默认图标，避免立即重试形成解码循环。
                if id == nil || id.flatMap({ self.appState.thumbnails.image(for: $0) }) != nil {
                    self.refreshStatusItem()
                }
            }
            .store(in: &cancellables)
        appState.objectWillChange
            .debounce(for: .milliseconds(120), scheduler: DispatchQueue.main)
            .map { [weak self] _ in self?.appState.featuredWallpaper }
            .removeDuplicates()
            .sink { [weak self] _ in self?.refreshStatusItem() }
            .store(in: &cancellables)
        updateVisibility(appState.showInMenuBar)
    }

    private func updateVisibility(_ visible: Bool) {
        if visible {
            installStatusItemIfNeeded()
        } else {
            closePopover()
            if let statusItem {
                NSStatusBar.system.removeStatusItem(statusItem)
            }
            statusItem = nil
        }
    }

    private func installStatusItemIfNeeded() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let image = NSImage(systemSymbolName: "photo.on.rectangle.angled", accessibilityDescription: "DeskGlow")
            image?.isTemplate = true
            button.image = image
            button.toolTip = "DeskGlow"
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        statusItem = item
        refreshStatusItem()
    }

    /// 菜单栏图标旁是否显示当前壁纸名称。
    private func refreshStatusItem() {
        guard let item = statusItem, let button = item.button else { return }
        let name = appState.menuBarShowName ? appState.featuredWallpaper?.shortName : nil
        if appState.menuBarShowThumbnail, let wallpaper = appState.featuredWallpaper {
            if appState.thumbnails.image(for: wallpaper.id) == nil {
                appState.thumbnails.request(wallpaper)
            }
            if let thumb = appState.thumbnails.image(for: wallpaper.id) {
                let image = NSImage(cgImage: thumb, size: NSSize(width: 18, height: 18))
                image.isTemplate = false
                button.image = image
            } else {
                let fallback = NSImage(systemSymbolName: "photo.on.rectangle.angled", accessibilityDescription: "DeskGlow")
                fallback?.isTemplate = true
                button.image = fallback
            }
        } else {
            let image = NSImage(systemSymbolName: "photo.on.rectangle.angled", accessibilityDescription: "DeskGlow")
            image?.isTemplate = true
            button.image = image
        }
        if let name, !name.isEmpty {
            let truncated = name.count > 14 ? String(name.prefix(13)) + "…" : name
            item.length = NSStatusItem.variableLength
            button.imagePosition = .imageLeading
            button.title = " " + truncated
        } else {
            item.length = NSStatusItem.squareLength
            button.imagePosition = .imageOnly
            button.title = ""
        }
        button.toolTip = name.map { "DeskGlow · \($0)" } ?? "DeskGlow"
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        if let popover, popover.isShown {
            popover.performClose(nil)
            return
        }
        if Date().timeIntervalSince(lastCloseDate) < 0.25 {
            return
        }
        showPopover(relativeTo: sender)
    }

    private func showPopover(relativeTo button: NSStatusBarButton) {
        if popover == nil {
            let popover = NSPopover()
            popover.behavior = .transient
            popover.animates = true
            popover.delegate = self
            let panel = MenuBarPanel(onOpenMainWindow: { [weak self] section in
                self?.closePopover()
                self?.openMainWindow(section)
            })
            let hosting = NSHostingController(rootView: panel.environmentObject(appState))
            hosting.sizingOptions = [.preferredContentSize]
            popover.contentViewController = hosting
            self.popover = popover
        }
        guard let popover else { return }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    private func closePopover() {
        popover?.performClose(nil)
    }

    func popoverDidClose(_ notification: Notification) {
        lastCloseDate = Date()
    }
}
