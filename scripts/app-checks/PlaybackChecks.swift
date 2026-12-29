import Foundation

@MainActor
extension AppChecks {
    static func display(_ id: String, isMain: Bool = false) -> DisplayInfo {
        let frame = CGRect(x: isMain ? 0 : 1920, y: 0, width: 1920, height: 1080)
        return DisplayInfo(id: id, name: id, frame: frame, visibleFrame: frame, pixelWidth: 1920,
                           pixelHeight: 1080, scale: 1, isMain: isMain)
    }

    static func checkPlayback(_ state: AppState, items: [Wallpaper]) {
        let ids = items.map(\.id)
        let calendar = Calendar.current
        let date = calendar.date(from: DateComponents(year: 2025, month: 2, day: 11, hour: 12, minute: 27))!
        let slot = TimeSlot.current(for: date)
        let display = display("main", isMain: true)
        state.displays = [display, Self.display("other"), Self.display("third")]
        state.scheduleWallpapers = [:]
        state.schedulePlaylists = [:]
        check(state.nextScheduleCheck(after: date) == nil, "未启用任何计划时无定时唤醒")
        state.nightDimEnabled = true
        check(state.nextScheduleCheck(after: date) == date.addingTimeInterval(33 * 60), "仅开启夜间调暗也能在跨整点时更新")
        state.nightDimEnabled = false
        state.apply(items[0])
        let pair = state.createPlaylist(named: "pair", wallpaperIDs: [ids[1], ids[2]])
        let single = state.createPlaylist(named: "single", wallpaperIDs: [ids[3]])
        state.scheduleEnabled = true
        state.schedulePlaylists = [slot: pair.id]
        state.applyScheduleIfNeeded(now: date)
        let scheduled = state.currentWallpaperID!
        check(pair.wallpaperIDs.contains(scheduled), "当前时段第一次进入会选取列表内壁纸")
        for i in 1...30 { state.applyScheduleIfNeeded(now: date.addingTimeInterval(Double(20 * i))) }
        check(state.currentWallpaperID == scheduled && state.previousWallpaperID == ids[0], "同一时段连续检查不随机跳图")
        state.apply(items[4])
        state.applyScheduleIfNeeded(now: date.addingTimeInterval(640))
        check(state.currentWallpaperID == ids[4], "时段内手动选图不会在下一次检查时被覆盖")
        state.lastAppliedScheduleSlot = nil
        state.apply(items[1])
        state.applyScheduleIfNeeded(now: date)
        check(state.currentWallpaperID == ids[1], "重开应用时保留已在本时段列表中的壁纸")
        state.rotationEnabled = true
        state.rotationInterval = .tenSeconds
        state.lastRotationDate = date
        state.performRotationIfNeeded(now: date.addingTimeInterval(9))
        check(state.currentWallpaperID == ids[1], "轮换必须等满设定间隔")
        state.performRotationIfNeeded(now: date.addingTimeInterval(10))
        check(state.currentWallpaperID == ids[2], "启用轮换后按时段列表顺序切换")
        state.schedulePlaylists = [:]
        state.scheduleWallpapers = [slot: ids[4]]
        state.applyScheduleIfNeeded(force: true, now: date)
        state.performRotationIfNeeded(now: date.addingTimeInterval(10))
        check(state.currentWallpaperID == ids[4], "固定时段不被普通轮换覆盖")
        state.rotationEnabled = false
        state.scheduleWallpapers = [:]
        state.schedulePlaylists = [.night: pair.id]
        let night = calendar.date(bySettingHour: 22, minute: 45, second: 0, of: date)!
        state.applyScheduleIfNeeded(now: night)
        let nightID = state.currentWallpaperID
        state.applyScheduleIfNeeded(now: night.addingTimeInterval(3 * 3600))
        check(state.currentWallpaperID == nightID, "零点前后属于同一夜间时段")
        state.applyScheduleIfNeeded(now: night.addingTimeInterval(24 * 3600))
        check(state.currentWallpaperID != nightID, "隔日同一时段恢复时重新判断")
        state.setScheduleEnabled(false)
        state.apply(items[0])
        state.setDisplayMode(.custom)
        state.setDisplayWallpaper(ids[2], displayID: "other")
        state.perScreenAssignments["offline"] = ids[5]
        state.setDisplayWallpaper(ids[1], displayID: "main")
        state.setFollowMain(true, displayID: "other")
        state.setDisplayWallpaper(nil, displayID: "third")
        check(state.featuredWallpaper?.id == ids[1] && state.wallpaperForDisplay("other")?.id == ids[1], "独立模式按主屏实际壁纸展示跟随状态")
        check(!state.isUsing(ids[2]) && !state.isUsing(ids[5]), "跟随前的壁纸与离线分配不显示正在使用")
        state.setPerDisplayRotationPlaylist(pair.id, displayID: "main")
        state.setRotationPlaylist(single.id)
        state.rotateNow()
        check(state.wallpaperForDisplay("main")?.id == ids[2] && state.previousWallpaperID == ids[1], "全局列表仅一张时仍可独立轮换主屏")
        check(state.perScreenAssignments["other"] == ids[2] && state.perScreenAssignments["offline"] == ids[5] && state.perScreenAssignments["third"] == nil, "轮换保留跟随屏、离线屏和未分配屏")
        state.rotateRandom()
        check(state.wallpaperForDisplay("main")?.id == ids[1], "随机切换遵守每屏播放列表")
        state.setFollowMain(false, displayID: "other")
        check(state.wallpaperForDisplay("other")?.id == ids[2], "取消跟随后还原独立分配")
        state.apply(items[4], toDisplay: "other")
        state.applyPreviousWallpaper()
        check(state.displayMode == .custom && state.wallpaperForDisplay("main")?.id == ids[2] && state.wallpaperForDisplay("other")?.id == ids[4], "副屏操作不污染主屏上一张，返回不退出独立模式")
        state.focusedDisplayID = "other"
        state.apply(items[6])
        check(state.displayMode == .custom && state.wallpaperForDisplay("other")?.id == ids[6] && state.wallpaperForDisplay("main")?.id == ids[2], "普通应用只改变当前选中的独立显示器")
        state.setDisplayMode(.mirror)
        check(state.featuredWallpaper?.id == ids[2] && state.currentWallpaperID == ids[2], "切回镜像沿用实际主屏壁纸")
        state.addScheduledTask(hour: 12, minute: 28, wallpaperID: ids[7], playlistID: nil)
        check(state.nextScheduleCheck(after: date) == date.addingTimeInterval(60), "定时器按最近的启用任务唤醒")
        let taskTime = date.addingTimeInterval(60)
        check(state.runDueScheduledTasks(now: taskTime) && state.currentWallpaperID == ids[7], "定时任务在指定分钟执行")
        check(!state.runDueScheduledTasks(now: taskTime.addingTimeInterval(30)), "同一分钟不重复执行")
        state.setScheduledTaskEnabled(state.scheduledTasks[0].id, enabled: false)
        check(state.nextScheduleCheck(after: date) == nil, "禁用全部定时任务后不再唤醒")
        state.addAppRule(bundleID: "test", appName: "Test", wallpaperID: ids[0], activeHourStart: 8, activeHourEnd: 16)
        state.addAppRule(bundleID: "test", appName: "Test", wallpaperID: ids[1], activeHourStart: 16, activeHourEnd: 22)
        check(state.appRules.count == 2 && state.nextScheduleCheck(after: date) != nil, "同应用、同一屏幕可以设置多段规则")
        state.setAppearanceWallpaper(light: ids[3], dark: ids[4])
        check(state.featuredWallpaper?.id == ids[3] && state.windowPlan(includeAppRule: false).perScreen["main"]?.id == ids[3], "外观规则与界面当前壁纸一致")
        state.apply(items[5])
        check(state.featuredWallpaper?.id == ids[5], "手动选择在下一次外观变化前优先")
        state.setSystemDark(true)
        check(state.featuredWallpaper?.id == ids[4], "系统外观切换后继续应用外观规则")
        state.setCollage(enabled: true, ids: [ids[1], ids[2]])
        state.apply(items[0])
        check(!state.collageEnabled && state.featuredWallpaper?.id == ids[0], "应用新壁纸退出拼贴，保留原拼贴清单")
        state.usageTrackingStart = date
        let before = state.usageStats[ids[0]]?.totalSeconds ?? 0
        state.updateUsageTracking(stop: true, now: date.addingTimeInterval(100))
        check((state.usageStats[ids[0]]?.totalSeconds ?? 0) == before + 100, "镜像屏累计时长只计算一次")
        check(!SystemMonitor.coversScreen(window: display.frame, screen: Self.display("other").frame), "同样大小的窗口在另一块屏幕上不误判全屏")
        check(SystemMonitor.coversScreen(window: display.frame, screen: display.frame), "同一屏幕的全屏窗口正确识别")
        state.isSleeping = true
        check(state.shouldPausePlayback, "系统休眠时停止动态播放")
        state.isSleeping = false
        state.refreshLockState(locked: true)
        check(state.shouldPausePlayback, "锁屏自动暂停")
        state.refreshLockState(locked: false)
        check(!state.shouldPausePlayback, "解锁后正常恢复")
    }
}
