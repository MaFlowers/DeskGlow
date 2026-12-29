import AppKit
import AVFoundation
import Carbon.HIToolbox
import Combine
import CoreGraphics
import SwiftUI

// MARK: - 播放列表、自动轮换、按时间段切换与定时任务

@MainActor
extension AppState {
    var activePlaylist: Playlist? {
        guard let rotationPlaylistID else { return nil }
        return playlists.first { $0.id == rotationPlaylistID }
    }

    var isPlaybackPaused: Bool {
        shouldPausePlayback
    }

    func playlistQueue(_ id: UUID?) -> [Wallpaper] {
        guard let id, let playlist = playlists.first(where: { $0.id == id }) else { return [] }
        return playlist.wallpaperIDs.compactMap { wallpaperIndex[$0] }
    }

    var rotationQueue: [Wallpaper] { rotationQueue(at: Date()) }

    func rotationQueue(at date: Date) -> [Wallpaper] {
        let slot = TimeSlot.current(for: date, startHours: scheduleStartHours)
        if scheduleEnabled, let id = schedulePlaylists[slot] {
            let items = playlistQueue(id)
            if !items.isEmpty { return items }
        }
        if WallpaperRules.isWeekend(date: date), let weekendPlaylistID {
            let items = playlistQueue(weekendPlaylistID)
            if !items.isEmpty { return items }
        }
        let items = playlistQueue(rotationPlaylistID)
        return items.isEmpty ? wallpapers : items
    }

    func isFixedSlot(at date: Date) -> Bool {
        guard scheduleEnabled else { return false }
        let slot = TimeSlot.current(for: date, startHours: scheduleStartHours)
        return wallpaper(id: scheduleWallpapers[slot]) != nil && playlistQueue(schedulePlaylists[slot]).isEmpty
    }

    // MARK: - 播放列表
    @discardableResult
    func createPlaylist(named name: String, wallpaperIDs: [UUID] = []) -> Playlist {
        let base = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = base.isEmpty ? nextDefaultPlaylistName() : base
        var seen = Set<UUID>()
        let playlist = Playlist(name: finalName, wallpaperIDs: wallpaperIDs.filter { wallpaperIndex[$0] != nil && seen.insert($0).inserted })
        playlists.append(playlist)
        saveState()
        return playlist
    }

    func nextDefaultPlaylistName() -> String {
        let existing = Set(playlists.map { $0.name })
        var index = playlists.count + 1
        while existing.contains(L10n.t("播放列表 %@", String(index))) {
            index += 1
        }
        return L10n.t("播放列表 %@", String(index))
    }

    func setPlaylistNote(_ id: UUID, note: String) {
        guard let index = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[index].note = String(note.prefix(200))
        saveState()
    }

    func renamePlaylist(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[index].name = trimmed
        saveState()
    }

    func deletePlaylist(_ id: UUID) {
        playlists.removeAll { $0.id == id }
        if rotationPlaylistID == id {
            rotationPlaylistID = nil
            lastRotationDate = Date()
            refreshRotationTimer()
        }
        pruneDanglingReferences()
        refreshDesktop()
        saveState()
    }

    func addToPlaylist(_ wallpaperID: UUID, playlistID: UUID) {
        addToPlaylist([wallpaperID], playlistID: playlistID)
    }

    @discardableResult
    func addToPlaylist(_ ids: [UUID], playlistID: UUID) -> Int {
        guard let index = playlists.firstIndex(where: { $0.id == playlistID }) else { return 0 }
        var seen = Set(playlists[index].wallpaperIDs)
        let additions = ids.filter { wallpaperIndex[$0] != nil && seen.insert($0).inserted }
        guard !additions.isEmpty else { return 0 }
        playlists[index].wallpaperIDs.append(contentsOf: additions)
        if videoPlaylistEnabled && videoPlaylistID == playlistID { refreshDesktop() }
        saveState()
        return additions.count
    }

    func removeFromPlaylist(_ wallpaperID: UUID, playlistID: UUID) {
        guard let index = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        playlists[index].wallpaperIDs.removeAll { $0 == wallpaperID }
        if videoPlaylistEnabled && videoPlaylistID == playlistID { refreshDesktop() }
        saveState()
    }

    func movePlaylistWallpaper(_ wallpaperID: UUID, playlistID: UUID, to targetIndex: Int) {
        guard let index = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        playlists[index].wallpaperIDs = WallpaperRules.movingPlaylistWallpaper(
            playlists[index].wallpaperIDs,
            id: wallpaperID,
            to: targetIndex
        )
        if videoPlaylistEnabled && videoPlaylistID == playlistID { refreshDesktop() }
        saveState()
    }

    func setRotationPlaylist(_ id: UUID?) {
        rotationPlaylistID = id
        lastRotationDate = Date()
        saveState()
        refreshRotationTimer()
    }

    // MARK: - 轮换与按时间段切换
    func setRotationEnabled(_ enabled: Bool) {
        rotationEnabled = enabled
        if enabled {
            lastRotationDate = Date()
            let queue = rotationQueue
            if queue.isEmpty {
                scheduleToast(L10n.t("toast.rotatingEmpty"), kind: .info)
            } else if queue.count == 1 {
                scheduleToast(L10n.t("toast.rotatingOne"), kind: .info)
            } else {
                scheduleToast(L10n.t("toast.rotatingOn", rotationInterval.label))
            }
        }
        saveState()
        refreshRotationTimer()
    }

    func setRotationInterval(_ interval: RotationInterval) {
        rotationInterval = interval
        if rotationEnabled {
            lastRotationDate = Date()
        }
        saveState()
        refreshRotationTimer()
    }

    func setRotationOrder(_ order: RotationOrder) {
        rotationOrder = order
        saveState()
    }

    func setScheduleEnabled(_ enabled: Bool) {
        scheduleEnabled = enabled
        if !enabled {
            lastAppliedScheduleSlot = nil
        }
        saveState()
        if enabled {
            applyScheduleIfNeeded(force: true)
        }
        refreshScheduleTimer()
    }

    func setScheduleStartHour(_ hour: Int, for slot: TimeSlot) {
        let clamped = min(23, max(0, hour))
        var hours = TimeSlot.normalizedStartHours(scheduleStartHours)
        let previous = hours[slot] ?? slot.defaultStartHour
        guard clamped != previous else { return }
        if let conflict = hours.first(where: { $0.key != slot && $0.value == clamped })?.key {
            hours[conflict] = previous
        }
        hours[slot] = clamped
        scheduleStartHours = TimeSlot.normalizedStartHours(hours)
        saveState()
        applyScheduleIfNeeded()
        refreshScheduleTimer()
    }

    func resetScheduleStartHours() {
        scheduleStartHours = TimeSlot.defaultStartHours
        saveState()
        applyScheduleIfNeeded()
        refreshScheduleTimer()
    }

    func setSchedulePlaylist(_ slot: TimeSlot, playlistID: UUID?) {
        if let playlistID {
            schedulePlaylists[slot] = playlistID
            // 选了播放列表就清除该时段的单张壁纸，二者互斥
            scheduleWallpapers.removeValue(forKey: slot)
        } else {
            schedulePlaylists.removeValue(forKey: slot)
        }
        saveState()
        if scheduleEnabled && TimeSlot.current(startHours: scheduleStartHours) == slot {
            applyScheduleIfNeeded(force: true)
        }
    }

    func setWeekendPlaylist(_ id: UUID?) {
        weekendPlaylistID = id
        saveState()
    }

    func setScheduleWallpaper(_ slot: TimeSlot, wallpaperID: UUID?) {
        if let wallpaperID {
            scheduleWallpapers[slot] = wallpaperID
            // 选了单张壁纸就清除该时段的播放列表，二者互斥（避免播放列表优先级让选择看起来无效）
            schedulePlaylists.removeValue(forKey: slot)
        } else {
            scheduleWallpapers.removeValue(forKey: slot)
        }
        saveState()
        if scheduleEnabled && TimeSlot.current(startHours: scheduleStartHours) == slot {
            applyScheduleIfNeeded(force: true)
        }
    }

    func rotateNow() {
        advanceWallpapers(order: rotationOrder, automatic: false)
    }

    func rotateRandom() {
        advanceWallpapers(order: .shuffle, automatic: false)
    }

    /// 定时、菜单栏、快捷键和界面按钮共用同一套队列选择及上一张记录。
    @discardableResult
    func advanceWallpapers(order: RotationOrder, automatic: Bool, now: Date = Date()) -> Bool {
        let queue = rotationQueue(at: now)
        var changedIDs: [UUID] = []
        if displayMode == .custom {
            var updates = perScreenAssignments
            for displayID in independentDisplayIDs {
                let scoped = playlistQueue(perDisplayRotationPlaylist[displayID])
                let displayQueue = scoped.isEmpty ? queue : scoped
                let current = updates[displayID]
                guard let next = WallpaperRules.nextWallpaper(in: displayQueue, after: current, order: order),
                      next.id != current else { continue }
                if displayID == mainDisplayID { rememberPreviousMain(replacingWith: next.id) }
                updates[displayID] = next.id
                changedIDs.append(next.id)
            }
            if !changedIDs.isEmpty { perScreenAssignments = updates }
        } else if let next = WallpaperRules.nextWallpaper(in: queue, after: effectiveCurrentID, order: order),
                  next.id != effectiveCurrentID {
            rememberPreviousMain(replacingWith: next.id)
            currentWallpaperID = next.id
            changedIDs.append(next.id)
        }
        guard !changedIDs.isEmpty else {
            if !automatic { scheduleToast(L10n.t("toast.needTwo"), kind: .info) }
            return false
        }
        if !automatic && collageEnabled { collageEnabled = false }
        if !appearanceWallpaper.isEmpty { appearanceOverrideSuspended = true }
        noteWallpapersUsed(changedIDs, now: now)
        restartRotationClock(now: now)
        refreshDesktop()
        saveState()
        return true
    }

    var quickSwitchWallpapers: [Wallpaper] {
        WallpaperRules.quickSwitch(recentWallpaperIDs, wallpapers: wallpapers, index: wallpaperIndex)
    }

    func performRotationIfNeeded(now: Date = Date()) {
        guard rotationEnabled else { return }
        guard let last = lastRotationDate, last <= now else {
            restartRotationClock(now: now)
            return
        }
        guard now.timeIntervalSince(last) >= Double(rotationInterval.rawValue) else {
            refreshRotationTimer()
            return
        }
        if isFixedSlot(at: now) || collageEnabled || !advanceWallpapers(order: rotationOrder, automatic: true, now: now) {
            restartRotationClock(now: now)
        }
    }

    var effectiveCurrentID: UUID? { featuredWallpaper?.id }

    /// 不为未分配、离线或跟随主屏的显示器写入新分配。
    @discardableResult
    func applyTimedWallpaper(_ id: UUID, now: Date) -> Bool {
        if displayMode == .custom {
            let targets = independentDisplayIDs.filter { perScreenAssignments[$0] != id }
            guard !targets.isEmpty else { return false }
            if let main = mainDisplayID, targets.contains(main) { rememberPreviousMain(replacingWith: id) }
            var next = perScreenAssignments
            for displayID in targets { next[displayID] = id }
            perScreenAssignments = next
        } else {
            guard resolvedGlobalWallpaper?.id != id else { return false }
            rememberPreviousMain(replacingWith: id)
            if !appearanceWallpaper.isEmpty { appearanceOverrideSuspended = true }
            currentWallpaperID = id
        }
        noteWallpapersUsed([id], now: now)
        restartRotationClock(now: now)
        return true
    }

    func applyScheduleIfNeeded(force: Bool = false, now: Date = Date()) {
        guard scheduleEnabled || nightDimEnabled else { return }
        let slot = TimeSlot.current(for: now, startHours: scheduleStartHours)
        // 凌晨仍属于前一日的晚间；休眠一整天后，同名时段也应重新判断。
        let calendar = Calendar.current
        let start = scheduleStartHours[slot] ?? slot.defaultStartHour
        let today = calendar.startOfDay(for: now)
        let day = calendar.component(.hour, from: now) < start
            ? calendar.date(byAdding: .day, value: -1, to: today) ?? today : today
        let firstCheck = lastAppliedScheduleSlot == nil
        let slotChanged = lastAppliedScheduleSlot != slot
        guard force || slotChanged || lastScheduleDay != day else { return }
        lastAppliedScheduleSlot = slot
        lastScheduleDay = day

        var target: UUID?
        if scheduleEnabled && !collageEnabled {
            let queue = playlistQueue(schedulePlaylists[slot])
            if !queue.isEmpty {
                // 启动时若已在本时段的列表中，保留上次桌面。
                let resume = firstCheck && !force && queue.contains { $0.id == effectiveCurrentID }
                if !resume { target = WallpaperRules.pickFromScheduleQueue(queue, avoiding: effectiveCurrentID)?.id }
            } else {
                target = wallpaper(id: scheduleWallpapers[slot])?.id
            }
        }
        let changed = target.map { applyTimedWallpaper($0, now: now) } ?? false
        if changed || (slotChanged && nightDimEnabled) { refreshDesktop() }
        if changed { saveState() }
    }

    var weekendPlaylistActive: Bool {
        guard let weekendPlaylistID else { return false }
        return WallpaperRules.isWeekend() && playlists.contains { $0.id == weekendPlaylistID && !$0.wallpaperIDs.isEmpty }
    }

    func restartRotationClock(now: Date = Date()) {
        lastRotationDate = now
        refreshRotationTimer()
    }

    func refreshRotationTimer() {
        rotationTimer?.invalidate()
        rotationTimer = nil
        guard isRunning, rotationEnabled, !isSleeping, !isSessionInactive, !collageEnabled else { return }
        let now = Date()
        if lastRotationDate == nil || (lastRotationDate ?? now) > now { lastRotationDate = now }
        let interval = Double(rotationInterval.rawValue)
        let due = (lastRotationDate ?? now).addingTimeInterval(interval)
        let timer = Timer(fire: max(due, now), interval: 0, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.processClockChange()
            }
        }
        timer.tolerance = min(1, interval * 0.02)
        RunLoop.main.add(timer, forMode: .common)
        rotationTimer = timer
    }

    /// 设置一个单次日历计时器，只在有任务的分钟或需要重算规则的整点唤醒。
    func nextScheduleCheck(after now: Date, calendar: Calendar = .current) -> Date? {
        let watchHours = scheduleEnabled || nightDimEnabled || appRules.contains {
            $0.isEnabled && $0.activeHourStart != nil && $0.activeHourEnd != nil
        }
        var next = watchHours ? calendar.dateInterval(of: .hour, for: now)?.end : nil
        for task in scheduledTasks where task.isEnabled {
            let time = DateComponents(hour: task.hour, minute: task.minute, second: 0)
            if let date = calendar.nextDate(after: now, matching: time, matchingPolicy: .nextTime),
               next == nil || date < (next ?? .distantFuture) {
                next = date
            }
        }
        return next
    }

    func refreshScheduleTimer() {
        scheduleTimer?.invalidate()
        scheduleTimer = nil
        guard isRunning, !isSleeping, !isSessionInactive, let next = nextScheduleCheck(after: Date()) else { return }
        let timer = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.processClockChange() }
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        scheduleTimer = timer
    }

    func processClockChange(now: Date = Date()) {
        guard !isSleeping && !isSessionInactive else { return }
        applyScheduleIfNeeded(now: now)
        let hour = Calendar.current.component(.hour, from: now)
        if hour != lastRuleHour {
            lastRuleHour = hour
            updateAppRuleOverride()
        }
        runDueScheduledTasks(now: now)
        performRotationIfNeeded(now: now)
        refreshScheduleTimer()
    }

    func startTimers() {
        lastRuleHour = Calendar.current.component(.hour, from: Date())
        applyScheduleIfNeeded()
        runDueScheduledTasks()
        refreshRotationTimer()
        refreshScheduleTimer()
    }

    func togglePause() {
        if shouldPausePlayback && !isManuallyPaused {
            scheduleToast(L10n.t("系统条件触发了自动暂停，条件解除后会继续播放"), kind: .info)
            return
        }
        isManuallyPaused.toggle()
        refreshDesktop()
        let text = isManuallyPaused ? L10n.t("toast.paused")
            : shouldPausePlayback ? L10n.t("系统条件触发了自动暂停，条件解除后会继续播放") : L10n.t("toast.resumed")
        scheduleToast(text, kind: .info)
    }

    // MARK: - 定时任务
    func addScheduledTask(hour: Int, minute: Int, wallpaperID: UUID?, playlistID: UUID?) {
        let task = ScheduledTask(hour: hour, minute: minute, wallpaperID: wallpaperID, playlistID: playlistID)
        scheduledTasks.append(task)
        scheduledTasks.sort { ($0.hour, $0.minute) < ($1.hour, $1.minute) }
        refreshScheduleTimer()
        saveState()
    }

    func removeScheduledTask(_ id: UUID) {
        scheduledTasks.removeAll { $0.id == id }
        lastTaskTrigger.removeValue(forKey: id)
        refreshScheduleTimer()
        saveState()
    }

    func setScheduledTaskEnabled(_ id: UUID, enabled: Bool) {
        guard let index = scheduledTasks.firstIndex(where: { $0.id == id }) else { return }
        scheduledTasks[index].isEnabled = enabled
        refreshScheduleTimer()
        saveState()
    }

    @discardableResult
    func runDueScheduledTasks(now: Date = Date()) -> Bool {
        guard !scheduledTasks.isEmpty else { return false }
        let due = WallpaperRules.dueTasks(scheduledTasks, at: now)
        guard !due.isEmpty else { return false }
        let stamp = Self.taskStamp(for: now)
        var triggered = false
        var changed = false
        for task in due where lastTaskTrigger[task.id] != stamp {
            let queue = playlistQueue(task.playlistID)
            guard let target = WallpaperRules.pickFromScheduleQueue(queue, avoiding: effectiveCurrentID)
                    ?? wallpaper(id: task.wallpaperID) else { continue }
            lastTaskTrigger[task.id] = stamp
            triggered = true
            if collageEnabled { collageEnabled = false }
            changed = applyTimedWallpaper(target.id, now: now) || changed
        }
        if triggered {
            if !changed { restartRotationClock(now: now) }
            refreshDesktop()
            saveState()
            scheduleToast(L10n.t("toast.taskDone"))
        }
        return triggered
    }

    static func taskStamp(for date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)-\(c.hour ?? 0):\(c.minute ?? 0)"
    }
}
