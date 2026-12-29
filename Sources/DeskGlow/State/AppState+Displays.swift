import AppKit
import AVFoundation
import Carbon.HIToolbox
import Combine
import CoreGraphics
import SwiftUI

// MARK: - 多显示器模式与每屏壁纸分配

@MainActor
extension AppState {
    var mainDisplayID: String? {
        displays.first(where: { $0.isMain })?.id ?? displays.first?.id
    }

    func isUsing(_ id: UUID) -> Bool {
        if collageEnabled { return collageWallpaperIDs.prefix(4).contains(id) }
        if displays.isEmpty { return resolvedGlobalWallpaper?.id == id }
        return displays.contains { playingWallpaperForDisplay($0.id)?.id == id }
    }

    func playingWallpaperForDisplay(_ displayID: String) -> Wallpaper? {
        let base = wallpaperForDisplay(displayID)
        guard base?.kind == .video, videoPlaylistEnabled, !collageEnabled,
              let item = wallpaper(id: playingVideoIDs[displayID]) else { return base }
        return item
    }

    func wallpaperForDisplay(_ displayID: String) -> Wallpaper? {
        guard displayMode == .custom else { return resolvedGlobalWallpaper }
        let sourceID = isFollowingMain(displayID) ? mainDisplayID ?? displayID : displayID
        return wallpaper(id: perScreenAssignments[sourceID])
    }

    /// 自动操作仅影响在线、已分配且独立播放的显示器。
    var independentDisplayIDs: [String] {
        displays.map(\.id).filter { perScreenAssignments[$0] != nil && !isFollowingMain($0) }
    }

    func setDisplayMode(_ mode: DisplayMode) {
        guard mode != displayMode else { return }
        if mode == .custom {
            let current = resolvedGlobalWallpaper?.id
            var assignments = perScreenAssignments
            for display in displays {
                assignments[display.id] = current
                followMainDisplays.remove(display.id)
            }
            perScreenAssignments = assignments
        } else if displayMode == .custom {
            // 沿用正在显示的主屏内容，避免退回进入独立模式前的旧图。
            currentWallpaperID = mainDisplayID.flatMap { wallpaperForDisplay($0)?.id }
                ?? displays.lazy.compactMap { self.wallpaperForDisplay($0.id)?.id }.first
            if !appearanceWallpaper.isEmpty { appearanceOverrideSuspended = true }
        }
        displayMode = mode
        refreshDesktop()
        saveState()
    }

    func applyToAllDisplays(_ wallpaper: Wallpaper) {
        guard wallpaperIndex[wallpaper.id] != nil else { return }
        guard displayMode == .custom else { apply(wallpaper); return }
        rememberPreviousMain(replacingWith: wallpaper.id)
        beginExplicitSelection()
        var assignments = perScreenAssignments
        for display in displays { assignments[display.id] = wallpaper.id }
        perScreenAssignments = assignments
        noteWallpapersUsed([wallpaper.id])
        refreshDesktop()
        saveState()
        scheduleToast(L10n.t("已应用到所有显示器「%@」", wallpaper.shortName))
    }

    func assignForCurrentMode(_ wallpaper: Wallpaper, displayID: String) {
        if displayMode == .custom {
            apply(wallpaper, toDisplay: displayID)
        } else {
            apply(wallpaper)
        }
    }

    func clearGlobalWallpaper() {
        guard displayMode != .custom else { return }
        rememberPreviousMain(replacingWith: nil)
        beginExplicitSelection()
        currentWallpaperID = nil
        rotationEnabled = false
        refreshRotationTimer()
        refreshDesktop()
        saveState()
    }

    func clearDisplayAssignment(_ displayID: String) {
        setDisplayWallpaper(nil, displayID: displayID)
    }

    func setFollowMain(_ follow: Bool, displayID: String) {
        guard displayID != mainDisplayID else { return }
        if follow { followMainDisplays.insert(displayID) }
        else { followMainDisplays.remove(displayID) }
        refreshDesktop()
        saveState()
    }

    func isFollowingMain(_ displayID: String) -> Bool {
        displayID != mainDisplayID && followMainDisplays.contains(displayID)
    }

    func setDisplayWallpaper(_ wallpaperID: UUID?, displayID: String) {
        guard displays.contains(where: { $0.id == displayID }) else { return }
        if let wallpaperID, wallpaperIndex[wallpaperID] == nil { return }
        if displayID == mainDisplayID { rememberPreviousMain(replacingWith: wallpaperID) }
        let oldGlobal = resolvedGlobalWallpaper?.id
        beginExplicitSelection()
        var assignments = perScreenAssignments
        if displayMode != .custom {
            for display in displays {
                assignments[display.id] = oldGlobal
                followMainDisplays.remove(display.id)
            }
            displayMode = .custom
        }
        assignments[displayID] = wallpaperID
        perScreenAssignments = assignments
        followMainDisplays.remove(displayID)
        if let wallpaperID { noteWallpapersUsed([wallpaperID]) }
        refreshDesktop()
        saveState()
    }

    // MARK: - 每屏轮换范围
    func setPerDisplayRotationPlaylist(_ playlistID: UUID?, displayID: String) {
        if let playlistID {
            perDisplayRotationPlaylist[displayID] = playlistID
        } else {
            perDisplayRotationPlaylist.removeValue(forKey: displayID)
        }
        saveState()
    }
}
