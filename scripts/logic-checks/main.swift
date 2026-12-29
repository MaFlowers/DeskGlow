import Foundation
import Carbon.HIToolbox

var failures = 0
var checks = 0
func check(_ condition: @autoclosure () -> Bool, _ name: String) {
    checks += 1
    if condition() {
        print("  ✓ \(name)")
    } else {
        failures += 1
        print("  ✗ \(name)")
    }
}

let cal = Calendar(identifier: .gregorian)
func hour(_ h: Int) -> Date {
    cal.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: h, minute: 30))!
}

func makeWallpaper(_ name: String, width: Int = 3840, height: Int = 2160, kind: WallpaperKind = .image) -> Wallpaper {
    Wallpaper(
        id: UUID(),
        name: name,
        url: URL(fileURLWithPath: "/tmp/\(name).jpg"),
        kind: kind,
        source: .library(relativePath: "\(name).jpg"),
        pixelWidth: width,
        pixelHeight: height,
        fileSize: 1024,
        duration: nil,
        folderName: nil,
        folderPath: nil,
        dateAdded: Date()
    )
}

print("== 轮换 ==")
let a = makeWallpaper("A"), b = makeWallpaper("B"), c = makeWallpaper("C")
let queue = [a, b, c]
check(WallpaperRules.nextWallpaper(in: queue, after: a.id, order: .sequential)?.id == b.id, "顺序：A 之后是 B")
check(WallpaperRules.nextWallpaper(in: queue, after: c.id, order: .sequential)?.id == a.id, "顺序：C 之后回到 A")
check(WallpaperRules.nextWallpaper(in: queue, after: nil, order: .sequential)?.id == a.id, "顺序：无当前时取第一张")
let shuffled = WallpaperRules.nextWallpaper(in: queue, after: a.id, order: .shuffle) { $0.first }
check(shuffled?.id != a.id, "随机：不会选到当前壁纸")
check(WallpaperRules.nextWallpaper(in: [], after: nil, order: .sequential) == nil, "空队列返回 nil")

print("== 独立显示器轮换 ==")
let custom = ["display-1": a.id, "display-2": b.id]
let rotated = WallpaperRules.rotateCustomAssignments(custom, queue: queue, order: .sequential)
check(rotated.changed, "发生轮换")
check(rotated.assignments["display-1"] == b.id, "屏幕 1：A → B")
check(rotated.assignments["display-2"] == c.id, "屏幕 2：B → C")
let partial = ["display-1": a.id]
let partialRotated = WallpaperRules.rotateCustomAssignments(partial, queue: queue, order: .sequential)
check(partialRotated.assignments["display-1"] == b.id, "仅分配的屏幕参与轮换")
check(partialRotated.assignments["display-2"] == nil, "未分配的屏幕保持未分配")
let single = ["display-1": a.id]
let singleRotated = WallpaperRules.rotateCustomAssignments(single, queue: [a, a], order: .sequential)
check(!singleRotated.changed, "队列只有同一张时不标记变化")

print("== 时间段 ==")
let sched = WallpaperRules.scheduleCustomAssignments(["display-1": a.id, "display-2": b.id], slotWallpaperID: c.id)
check(sched?["display-1"] == c.id && sched?["display-2"] == c.id, "独立模式：每块屏应用时段壁纸")
check(WallpaperRules.scheduleCustomAssignments([:], slotWallpaperID: c.id) == nil, "没有分配时不做修改")
check(WallpaperRules.scheduleCustomAssignments(["display-1": a.id], slotWallpaperID: nil) == nil, "时段未指定壁纸时不做修改")

print("== 独立模式分配解析 ==")
let wallpapers = [a, b]
check(WallpaperRules.assignedWallpaper(for: "display-1", in: ["display-1": a.id], wallpapers: wallpapers, mode: .custom)?.id == a.id, "已分配屏幕取自己的壁纸")
check(WallpaperRules.assignedWallpaper(for: "display-2", in: ["display-1": a.id], wallpapers: wallpapers, mode: .custom) == nil, "未分配屏幕不回退")
check(WallpaperRules.assignedWallpaper(for: "display-2", in: ["display-1": a.id], wallpapers: wallpapers, mode: .mirror)?.id == a.id, "mirror 模式单元素回退")
let seeded = WallpaperRules.seedAssignmentsForCustom(displays: ["display-1", "display-2", "display-3"], currentWallpaperID: a.id, targetDisplayID: "display-2")
check(seeded["display-1"] == a.id && seeded["display-3"] == a.id && seeded["display-2"] == nil, "首次进入独立模式：其他屏幕复制当前壁纸")
check(WallpaperRules.seedAssignmentsForCustom(displays: ["display-1"], currentWallpaperID: nil, targetDisplayID: "display-1").isEmpty, "无当前壁纸时为空")

print("== 最近使用 ==")
let r0: [UUID] = [a.id, b.id]
let r1 = WallpaperRules.recordingRecent(r0, id: c.id)
check(r1 == [c.id, a.id, b.id], "新使用的排在最前")
let r2 = WallpaperRules.recordingRecent(r1, id: a.id)
check(r2 == [a.id, c.id, b.id], "重复使用移到最前")
var many: [UUID] = []
for _ in 0..<20 { many.append(UUID()) }
var limited = many
for id in many { limited = WallpaperRules.recordingRecent(limited, id: id) }
check(limited.count == WallpaperRules.recentLimit, "最近使用上限 12")
let quick = WallpaperRules.quickSwitch([c.id, a.id], wallpapers: [a, b, c])
check(quick.map(\.id) == [c.id, a.id, b.id], "快速切换：最近使用在前，其余补齐")
let quickLimited = WallpaperRules.quickSwitch([], wallpapers: [a, b, c], limit: 2)
check(quickLimited.count == 2, "快速切换数量上限")

print("== 按应用规则 ==")
let rule = AppWallpaperRule(bundleID: "com.apple.Safari", appName: "Safari", wallpaperID: a.id)
let disabled = AppWallpaperRule(bundleID: "com.apple.Safari", appName: "Safari", wallpaperID: b.id, isEnabled: false)
check(AppWallpaperRules.matchingRule(for: "com.apple.Safari", rules: [disabled, rule])?.id == rule.id, "命中启用的规则")
check(AppWallpaperRules.matchingRule(for: "com.apple.Safari", rules: [disabled]) == nil, "停用的规则不生效")
check(AppWallpaperRules.matchingRule(for: nil, rules: [rule]) == nil, "无前台应用时不生效")
check(AppWallpaperRules.wallpaper(for: rule, in: [a, b])?.id == a.id, "解析规则壁纸")
check(AppWallpaperRules.wallpaper(for: rule, in: [b]) == nil, "壁纸被删除时返回 nil")

print("== 快捷键 ==")
let def = HotKeyBinding.nextDefault
check(def.keyCode == UInt32(kVK_ANSI_N), "默认下一张为 N")
check(def.displayString == "⌃⌥N", "默认下一张显示为 ⌃⌥N，实际：\(def.displayString)")
check(HotKeyBinding.pauseDefault.displayString == "⌃⌥B", "默认暂停显示为 ⌃⌥B")
let binding = HotKeyBinding(keyCode: UInt32(kVK_ANSI_K), modifiers: UInt32(cmdKey | shiftKey))
check(binding.displayString == "⇧⌘K", "组合键显示，实际：\(binding.displayString)")
check(binding.symbols == ["⇧", "⌘", "K"], "符号拆分")
let defaultKeys = HotKeyBinding.keyName(for: UInt32(kVK_Space))
check(defaultKeys == "空格", "空格键名称")

print("== 壁纸模型 ==")
let portrait = makeWallpaper("P", width: 1080, height: 1920)
let ultrawide = makeWallpaper("U", width: 5120, height: 1440)
let fullHD = makeWallpaper("F", width: 1920, height: 1080)
check(portrait.isPortrait && !portrait.isUltraWide, "竖屏识别")
check(ultrawide.isUltraWide && !ultrawide.isPortrait, "超宽屏识别")
check(a.is4KOrHigher && !fullHD.is4KOrHigher, "4K 识别")
check(LibraryAspectFilter.all.matches(fullHD), "全部比例匹配")
check(LibraryAspectFilter.portrait.matches(portrait), "竖屏筛选")
check(LibraryAspectFilter.ultrawide.matches(ultrawide), "超宽屏筛选")
check(LibraryAspectFilter.highResolution.matches(a), "4K 筛选")
check(!LibraryAspectFilter.landscape.matches(portrait), "横屏筛选排除竖屏")

print("== 时间段自定义 ==")
let defaultHours = TimeSlot.defaultStartHours
check(defaultHours[.morning] == 5 && defaultHours[.daytime] == 8 && defaultHours[.evening] == 17 && defaultHours[.night] == 20, "默认开始小时")
check(TimeSlot.rangeText(for: .morning) == "05:00 – 08:00", "默认区间文本：清晨")
check(TimeSlot.rangeText(for: .night) == "20:00 – 次日 05:00", "默认区间文本：夜间跨夜")
check(TimeSlot.current(for: hour(5), calendar: cal) == .morning, "默认 5 点属于清晨")
check(TimeSlot.current(for: hour(2), calendar: cal) == .night, "默认 2 点属于夜间")
var customHours = TimeSlot.defaultStartHours
customHours[.daytime] = 9
customHours[.evening] = 18
check(TimeSlot.current(for: hour(8), calendar: cal, startHours: customHours) == .morning, "自定义：8 点仍属清晨（白天改为 9 点开始）")
check(TimeSlot.current(for: hour(9), calendar: cal, startHours: customHours) == .daytime, "自定义：9 点进入白天")
check(TimeSlot.current(for: hour(18), calendar: cal, startHours: customHours) == .evening, "自定义：18 点进入傍晚")
check(TimeSlot.rangeText(for: .morning, startHours: customHours) == "05:00 – 09:00", "自定义区间：清晨 05–09")
check(TimeSlot.rangeText(for: .daytime, startHours: customHours) == "09:00 – 18:00", "自定义区间：白天 09–18")
var nightOnly = TimeSlot.defaultStartHours
nightOnly[.night] = 0
check(TimeSlot.current(for: hour(0), calendar: cal, startHours: nightOnly) == .night, "自定义：夜间从 0 点开始")
check(TimeSlot.rangeText(for: .night, startHours: nightOnly) == "00:00 – 05:00", "自定义：夜间 0 点开始到 5 点（同一天）")
check(TimeSlot.rangeText(for: .night, startHours: customHours) == "20:00 – 次日 05:00", "自定义跨夜区间文本")
let normalized = TimeSlot.normalizedStartHours([.morning: 99, .night: -3])
check(normalized[.morning] == 23 && normalized[.night] == 0, "开始小时越界归一化")
let ordered = TimeSlot.orderedSlots(startHours: customHours)
check(ordered.map { $0.slot } == [.morning, .daytime, .evening, .night], "按时段开始小时排序")

print("== 跟随主显示器 ==")
let fmWallpapers = [a, b]
let fmResolved = WallpaperRules.resolvedWallpaper(
    for: "display-2",
    in: ["display-1": a.id, "display-2": b.id],
    followMainDisplays: ["display-2"],
    mainDisplayID: "display-1",
    wallpapers: fmWallpapers
)
check(fmResolved?.id == a.id, "跟随主屏：取主屏壁纸")
let fmOwn = WallpaperRules.resolvedWallpaper(
    for: "display-2",
    in: ["display-1": a.id, "display-2": b.id],
    followMainDisplays: [],
    mainDisplayID: "display-1",
    wallpapers: fmWallpapers
)
check(fmOwn?.id == b.id, "不跟随时取自己的壁纸")
let fmUnassigned = WallpaperRules.resolvedWallpaper(
    for: "display-2",
    in: ["display-1": a.id],
    followMainDisplays: ["display-2"],
    mainDisplayID: "display-1",
    wallpapers: fmWallpapers
)
check(fmUnassigned?.id == a.id, "主屏有壁纸时跟随生效")
let fmMainUnassigned = WallpaperRules.resolvedWallpaper(
    for: "display-2",
    in: ["display-2": b.id],
    followMainDisplays: ["display-2"],
    mainDisplayID: "display-1",
    wallpapers: fmWallpapers
)
check(fmMainUnassigned == nil, "主屏未分配时跟随屏保持系统桌面")
let fmMainItself = WallpaperRules.resolvedWallpaper(
    for: "display-1",
    in: ["display-1": a.id, "display-2": b.id],
    followMainDisplays: ["display-1"],
    mainDisplayID: "display-1",
    wallpapers: fmWallpapers
)
check(fmMainItself?.id == a.id, "主屏自身始终取自己的壁纸")

print("== 桌面计划生成 ==")
let planMirror = WallpaperRules.plan(
    displayIDs: ["d1", "d2"], mode: .mirror, currentWallpaper: a,
    assignments: [:], wallpapers: [a, b]
)
check(planMirror.perScreen["d1"]?.id == a.id && planMirror.perScreen["d2"]?.id == a.id, "mirror：所有屏相同")
let planCustom = WallpaperRules.plan(
    displayIDs: ["d1", "d2"], mode: .custom, currentWallpaper: nil,
    assignments: ["d1": a.id], wallpapers: [a, b]
)
check(planCustom.perScreen["d1"]?.id == a.id && planCustom.perScreen["d2"] == nil, "custom：未分配屏幕不显示")
let planFollow = WallpaperRules.plan(
    displayIDs: ["d1", "d2"], mode: .custom, currentWallpaper: nil,
    assignments: ["d1": a.id, "d2": b.id], wallpapers: [a, b],
    followMainDisplays: ["d2"], mainDisplayID: "d1"
)
check(planFollow.perScreen["d2"]?.id == a.id, "custom + 跟随主屏")
let planRule = WallpaperRules.plan(
    displayIDs: ["d1", "d2"], mode: .custom, currentWallpaper: nil,
    assignments: ["d1": a.id, "d2": b.id], wallpapers: [a, b],
    appRuleWallpaper: b, includeAppRule: true
)
check(planRule.perScreen["d1"]?.id == b.id && planRule.perScreen["d2"]?.id == b.id, "应用规则覆盖窗口层：所有屏显示规则壁纸")
let planNoRule = WallpaperRules.plan(
    displayIDs: ["d1", "d2"], mode: .custom, currentWallpaper: nil,
    assignments: ["d1": a.id, "d2": b.id], wallpapers: [a, b],
    appRuleWallpaper: b, includeAppRule: false
)
check(planNoRule.perScreen["d1"]?.id == a.id && planNoRule.perScreen["d2"]?.id == b.id, "系统桌面计划不含应用规则覆盖")
let planExtend = WallpaperRules.plan(
    displayIDs: ["d1", "d2"], mode: .extend, currentWallpaper: a,
    assignments: [:], wallpapers: [a, b]
)
check(planExtend.spanWallpaper?.id == a.id, "extend：静态图跨屏延展")
let video = makeWallpaper("V", kind: .video)
let planExtendVideo = WallpaperRules.plan(
    displayIDs: ["d1", "d2"], mode: .extend, currentWallpaper: video,
    assignments: [:], wallpapers: [a, video]
)
check(planExtendVideo.spanWallpaper == nil && planExtendVideo.perScreen["d1"]?.id == video.id, "extend：视频退化为每屏相同")

print("== 标签与评分 ==")
var tagged = [makeWallpaper("T1"), makeWallpaper("T2")]
tagged[0].tags = ["夜景", "动漫"]
tagged[1].tags = ["工作"]
check(WallpaperRules.allTags(in: tagged) == ["工作", "动漫", "夜景"] || Set(WallpaperRules.allTags(in: tagged)) == Set(["夜景", "动漫", "工作"]), "汇总全部标签")
check(WallpaperRules.allTags(in: tagged).count == 3, "标签去重")
check(WallpaperRules.filterByTag(tagged, tag: "夜景").count == 1, "按标签筛选")
check(WallpaperRules.filterByTag(tagged, tag: "不存在").isEmpty, "不存在的标签返回空")
check(WallpaperRules.normalizedTags([" 夜景 ", "夜景", "动漫", ""]) == ["夜景", "动漫"], "标签规范化去重")
check(WallpaperRules.parseTags("夜景、动漫，工作, 夜景") == ["夜景", "动漫", "工作"], "解析逗号顿号分隔标签")
check(tagged[0].rating == 0, "默认未评分")

print("== 每屏轮换范围 ==")
let pl1 = Playlist(name: "列表A", wallpaperIDs: [a.id])
let pl2 = Playlist(name: "空列表", wallpaperIDs: [])
let queueA = WallpaperRules.rotationQueue(for: "d1", perDisplayPlaylist: ["d1": pl1.id], playlists: [pl1], wallpapers: [a, b], fallback: [a, b, c])
check(queueA.map(\.id) == [a.id], "指定播放列表作为该屏轮换队列")
let queueFallback = WallpaperRules.rotationQueue(for: "d2", perDisplayPlaylist: ["d1": pl1.id], playlists: [pl1], wallpapers: [a, b], fallback: [a, b, c])
check(queueFallback.map(\.id) == [a.id, b.id, c.id], "未指定时使用全局队列")
let queueEmpty = WallpaperRules.rotationQueue(for: "d1", perDisplayPlaylist: ["d1": pl2.id], playlists: [pl2], wallpapers: [a, b], fallback: [a, b, c])
check(queueEmpty.count == 3, "空播放列表回退全局队列")

print("== 按应用规则增强 ==")
let ruleSafari = AppWallpaperRule(bundleID: "com.apple.Safari", appName: "Safari", wallpaperID: a.id)
let ruleFullscreen = AppWallpaperRule(bundleID: "com.apple.Safari", appName: "Safari", wallpaperID: b.id, onlyWhenFullscreen: true)
check(AppWallpaperRules.matchingRule(for: "com.apple.Safari", rules: [ruleSafari, ruleFullscreen], isFullscreen: false)?.id == ruleSafari.id, "非全屏时只命中普通规则")
let onlyFull = [ruleFullscreen]
check(AppWallpaperRules.matchingRule(for: "com.apple.Safari", rules: onlyFull, isFullscreen: false) == nil, "仅全屏规则在非全屏时不生效")
check(AppWallpaperRules.matchingRule(for: "com.apple.Safari", rules: onlyFull, isFullscreen: true)?.id == ruleFullscreen.id, "仅全屏规则在全屏时生效")
check(AppWallpaperRules.targetDisplayIDs(for: ruleSafari, allDisplayIDs: ["d1", "d2"]) == ["d1", "d2"], "未指定显示器时覆盖所有屏幕")
let ruleOnD2 = AppWallpaperRule(bundleID: "com.x", appName: "X", wallpaperID: a.id, targetDisplayID: "d2")
check(AppWallpaperRules.targetDisplayIDs(for: ruleOnD2, allDisplayIDs: ["d1", "d2"]) == ["d2"], "指定显示器时只覆盖该屏幕")
check(AppWallpaperRules.targetDisplayIDs(for: ruleOnD2, allDisplayIDs: ["d1"]) == ["d1"], "目标显示器不存在时回退全部")

print("== 桌面计划：指定显示器的规则覆盖 ==")
let planPartialRule = WallpaperRules.plan(
    displayIDs: ["d1", "d2"], mode: .custom, currentWallpaper: nil,
    assignments: ["d1": a.id, "d2": a.id], wallpapers: [a, b],
    appRuleWallpaper: b, appRuleDisplayIDs: ["d2"], includeAppRule: true
)
check(planPartialRule.perScreen["d1"]?.id == a.id && planPartialRule.perScreen["d2"]?.id == b.id, "规则只覆盖指定显示器")
check(planPartialRule.mode == .custom, "部分覆盖时保持原模式")
let planFullRule = WallpaperRules.plan(
    displayIDs: ["d1", "d2"], mode: .custom, currentWallpaper: nil,
    assignments: ["d1": a.id, "d2": a.id], wallpapers: [a, b],
    appRuleWallpaper: b, appRuleDisplayIDs: nil, includeAppRule: true
)
check(planFullRule.perScreen["d1"]?.id == b.id && planFullRule.perScreen["d2"]?.id == b.id, "全屏规则覆盖所有屏幕")
check(planFullRule.mode == .mirror, "全屏覆盖时退化为 mirror")
let planNoPartialRule = WallpaperRules.plan(
    displayIDs: ["d1", "d2"], mode: .custom, currentWallpaper: nil,
    assignments: ["d1": a.id, "d2": a.id], wallpapers: [a, b],
    appRuleWallpaper: b, appRuleDisplayIDs: ["d2"], includeAppRule: false
)
check(planNoPartialRule.perScreen["d1"]?.id == a.id && planNoPartialRule.perScreen["d2"]?.id == a.id, "系统桌面计划不受规则影响")

print("== 播放控制与强度 ==")
check(VideoPlaybackRate.closest(0.5) == .half, "播放速度识别 0.5×")
check(VideoPlaybackRate.closest(2.0) == .double, "播放速度识别 2×")
check(VideoPlaybackRate.closest(1.2) == .normal, "播放速度就近识别")
check(VideoStillFrame.closest(3.0) == .threeSeconds, "封面帧识别 3 秒")
check(ParallaxStrength.strong.multiplier > ParallaxStrength.standard.multiplier, "视差强度递增")
check(GlowStrength.bright.opacity > GlowStrength.subtle.opacity, "光晕强度递增")

print("== 快捷键扩展 ==")
check(HotKeyBinding.randomDefault.displayString == "⌃⌥R", "默认随机快捷键显示")
check(HotKeyBinding.openMainDefault.displayString == "⌃⌥M", "默认打开主窗口快捷键显示")

print("== 多规则叠加（同一应用多显示器） ==")
let rMain = AppWallpaperRule(bundleID: "com.apple.Xcode", appName: "Xcode", wallpaperID: a.id, targetDisplayID: "d1")
let rSub = AppWallpaperRule(bundleID: "com.apple.Xcode", appName: "Xcode", wallpaperID: b.id, targetDisplayID: "d2")
let multi = AppWallpaperRules.matchingRules(for: "com.apple.Xcode", rules: [rMain, rSub])
check(multi.count == 2, "同一应用命中多条规则")
let overlay = AppWallpaperRules.overlay(for: multi, wallpapers: [a, b], allDisplayIDs: ["d1", "d2"])
check(overlay["d1"]?.id == a.id && overlay["d2"]?.id == b.id, "多规则按显示器分别覆盖")
let planOverlay = WallpaperRules.plan(
    displayIDs: ["d1", "d2"], mode: .custom, currentWallpaper: nil,
    assignments: ["d1": b.id, "d2": b.id], wallpapers: [a, b],
    appRuleOverlay: overlay, includeAppRule: true
)
check(planOverlay.perScreen["d1"]?.id == a.id && planOverlay.perScreen["d2"]?.id == b.id, "计划应用多规则叠加")
check(planOverlay.mode == .custom, "部分覆盖时保持模式")
let planOverlayFull = WallpaperRules.plan(
    displayIDs: ["d1", "d2"], mode: .custom, currentWallpaper: nil,
    assignments: ["d1": b.id, "d2": b.id], wallpapers: [a, b],
    appRuleOverlay: ["d1": a, "d2": b], includeAppRule: true
)
check(planOverlayFull.perScreen["d1"]?.id == a.id && planOverlayFull.perScreen["d2"]?.id == b.id, "全屏覆盖")
check(planOverlayFull.mode == .custom, "叠加表覆盖全部屏幕时保持原模式")
let planNoOverlay = WallpaperRules.plan(
    displayIDs: ["d1", "d2"], mode: .custom, currentWallpaper: nil,
    assignments: ["d1": b.id, "d2": b.id], wallpapers: [a, b],
    appRuleOverlay: overlay, includeAppRule: false
)
check(planNoOverlay.perScreen["d1"]?.id == b.id && planNoOverlay.perScreen["d2"]?.id == b.id, "系统桌面计划不含规则叠加")

print("== 时段播放列表 ==")
let slotPl = Playlist(name: "夜间列表", wallpaperIDs: [a.id, b.id])
let sq = WallpaperRules.scheduleQueue(for: .night, slotWallpaperID: c.id, slotPlaylistID: slotPl.id, playlists: [slotPl], wallpapers: [a, b, c])
check(sq.map(\.id) == [a.id, b.id], "时段播放列表优先于单张壁纸")
let sq2 = WallpaperRules.scheduleQueue(for: .night, slotWallpaperID: c.id, slotPlaylistID: nil, playlists: [slotPl], wallpapers: [a, b, c])
check(sq2.map(\.id) == [c.id], "未指定播放列表时用单张壁纸")
let emptyPl = Playlist(name: "空", wallpaperIDs: [])
let sq3 = WallpaperRules.scheduleQueue(for: .night, slotWallpaperID: c.id, slotPlaylistID: emptyPl.id, playlists: [emptyPl], wallpapers: [a, b, c])
check(sq3.map(\.id) == [c.id], "空播放列表回退单张壁纸")
check(WallpaperRules.pickFromScheduleQueue([a, b], avoiding: a.id)?.id == b.id, "时段内避免重复当前壁纸")
check(WallpaperRules.pickFromScheduleQueue([a], avoiding: a.id)?.id == a.id, "单元素队列直接返回")
check(WallpaperRules.pickFromScheduleQueue([], avoiding: nil) == nil, "空队列返回 nil")

print("== 周末与未使用 ==")
let weekendCal = Calendar(identifier: .gregorian)
// 2026-01-03 是周六，2026-01-05 是周一
let sat = weekendCal.date(from: DateComponents(year: 2026, month: 1, day: 3, hour: 12))!
let mon = weekendCal.date(from: DateComponents(year: 2026, month: 1, day: 5, hour: 12))!
check(WallpaperRules.isWeekend(date: sat, calendar: weekendCal), "周六判定为周末")
check(!WallpaperRules.isWeekend(date: mon, calendar: weekendCal), "周一不是周末")
let u1 = makeWallpaper("U1"), u2 = makeWallpaper("U2"), u3 = makeWallpaper("U3")
let uPlaylist = Playlist(name: "P", wallpaperIDs: [u2.id])
let unusedList = WallpaperRules.unusedWallpapers(
    [u1, u2, u3],
    favorites: [u3.id],
    playlists: [uPlaylist],
    currentWallpaperID: nil,
    perScreenAssignments: [:],
    scheduleWallpapers: [:],
    appRules: []
)
check(unusedList.map(\.id) == [u1.id], "未使用筛选：排除收藏与播放列表")
let unusedWithRule = WallpaperRules.unusedWallpapers(
    [u1, u2],
    favorites: [],
    playlists: [],
    currentWallpaperID: nil,
    perScreenAssignments: [:],
    scheduleWallpapers: [:],
    appRules: [AppWallpaperRule(bundleID: "x", appName: "X", wallpaperID: u1.id)]
)
check(unusedWithRule.map(\.id) == [u2.id], "未使用筛选：排除按应用规则引用的壁纸")

print("== 填充方式与场景扩展 ==")
check(WallpaperFillMode.allCases.count == 3, "填充方式三种")
check(LibrarySort.allCases.contains(.favoritesFirst), "排序包含收藏置顶")
var scene = WallpaperScene(
    name: "工作", currentWallpaperID: a.id, displayMode: .mirror,
    perScreenAssignments: [:], followMainDisplays: [],
    rotationEnabled: true, rotationInterval: .hourly, rotationOrder: .shuffle, rotationPlaylistID: pl1.id
)
check(scene.rotationEnabled && scene.rotationInterval == .hourly, "场景保存轮换设置")
let sceneData = try! JSONEncoder().encode(scene)
let decodedScene = try! JSONDecoder().decode(WallpaperScene.self, from: sceneData)
check(decodedScene.rotationPlaylistID == pl1.id && decodedScene.rotationOrder == .shuffle, "场景编解码往返")
// 旧版场景 JSON（无轮换字段）应能解码
let oldSceneJSON = #"{"id":"\#(UUID().uuidString)","name":"旧场景","displayMode":"mirror","perScreenAssignments":{},"followMainDisplays":[]}"#
let oldScene = try! JSONDecoder().decode(WallpaperScene.self, from: oldSceneJSON.data(using: .utf8)!)
check(oldScene.rotationEnabled == false && oldScene.rotationInterval == .thirtyMinutes, "旧场景 JSON 兼容默认值")
// 旧版 Wallpaper JSON（无 tags/rating）兼容
let oldWallpaperJSON = #"{"id":"\#(UUID().uuidString)","name":"旧图","url":"file:///tmp/x.jpg","kind":"image","source":{"library":{"relativePath":"x.jpg"}},"pixelWidth":100,"pixelHeight":100,"fileSize":1,"dateAdded":0}"#
let oldWallpaper = try? JSONDecoder().decode(Wallpaper.self, from: oldWallpaperJSON.data(using: .utf8)!)
check(oldWallpaper?.tags.isEmpty == true && oldWallpaper?.rating == 0, "旧壁纸 JSON 兼容默认 tags/rating")

print("== 定时任务 ==")
let task1 = ScheduledTask(hour: 9, minute: 30, wallpaperID: a.id)
check(task1.timeText == "09:30", "任务时间文本")
let date930 = cal.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 9, minute: 30))!
let date931 = cal.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 9, minute: 31))!
check(WallpaperRules.dueTasks([task1], at: date930, calendar: cal).count == 1, "到点任务命中")
check(WallpaperRules.dueTasks([task1], at: date931, calendar: cal).isEmpty, "未到点不命中")
let disabledTask = ScheduledTask(hour: 9, minute: 30, wallpaperID: a.id, isEnabled: false)
check(WallpaperRules.dueTasks([disabledTask], at: date930, calendar: cal).isEmpty, "停用任务不命中")
let pl1Full = Playlist(name: "A", wallpaperIDs: [a.id, b.id])
let taskPlaylist = ScheduledTask(hour: 9, minute: 30, playlistID: pl1Full.id)
let resolvedTask = WallpaperRules.taskTarget(taskPlaylist, wallpapers: [a, b], playlists: [pl1Full], avoiding: a.id)
check(resolvedTask?.id == b.id, "任务播放列表取非当前壁纸")
check(WallpaperRules.taskTarget(task1, wallpapers: [a, b], playlists: [], avoiding: nil)?.id == a.id, "任务单张壁纸")
let soon = ScheduledTask(hour: 10, minute: 0, wallpaperID: a.id)
let date0950 = cal.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 9, minute: 50))!
check(abs(soon.secondsUntilNext(after: date0950, calendar: cal) - 600) < 2, "距下次触发时间")

print("== 重复检测与统计 ==")
let dup1 = makeWallpaper("D1", width: 1920, height: 1080)
let dup2 = makeWallpaper("D2", width: 1920, height: 1080)
let dup3 = makeWallpaper("D3", width: 3840, height: 2160)
let dups = WallpaperRules.suspectedDuplicates(in: [dup1, dup2, dup3])
check(dups[dup1.id]?.contains(dup2.id) == true, "同分辨率同大小判定疑似重复")
check(dups[dup3.id] == nil, "不同分辨率不重复")
var stats = WallpaperRules.countingUsage([:], wallpaperID: a.id)
stats = WallpaperRules.accumulatingUsage(stats, wallpaperID: a.id, since: Date(timeIntervalSinceNow: -120), now: Date())
check(stats[a.id]?.count == 1 && (stats[a.id]?.totalSeconds ?? 0) > 100, "统计次数与时长累加")
stats = WallpaperRules.countingUsage(stats, wallpaperID: a.id)
check(stats[a.id]?.count == 2, "统计次数累加")

print("== 外观壁纸 ==")
let appearance = AppearanceWallpaper(lightID: a.id, darkID: b.id)
check(WallpaperRules.appearanceWallpaper(appearance, isDark: true, wallpapers: [a, b], fallback: nil)?.id == b.id, "深色取 dark")
check(WallpaperRules.appearanceWallpaper(appearance, isDark: false, wallpapers: [a, b], fallback: nil)?.id == a.id, "浅色取 light")
let partialAppearance = AppearanceWallpaper(lightID: a.id, darkID: nil)
check(WallpaperRules.appearanceWallpaper(partialAppearance, isDark: true, wallpapers: [a, b], fallback: nil)?.id == a.id, "缺少深色时回退浅色")
check(WallpaperRules.appearanceWallpaper(AppearanceWallpaper(), isDark: true, wallpapers: [a, b], fallback: b)?.id == b.id, "都未设置时回退当前壁纸")

print("== 拼贴 ==")
let collage = WallpaperRules.collageItems([a.id, b.id], wallpapers: [a, b])
check(collage.count == 4 && collage[0].id == a.id && collage[1].id == b.id && collage[2].id == a.id, "拼贴 2 张循环补齐 4 格")
let collage3 = WallpaperRules.collageItems([a.id, b.id, c.id], wallpapers: [a, b, c])
check(collage3.count == 4 && collage3[3].id == a.id, "拼贴 3 张第 4 格循环回第 1 张")
check(WallpaperRules.collageItems([], wallpapers: [a, b]).isEmpty, "空拼贴")

print("== 规则时段条件 ==")
let hourRule = AppWallpaperRule(bundleID: "com.x", appName: "X", wallpaperID: a.id, activeHourStart: 9, activeHourEnd: 18)
check(hourRule.isActive(atHour: 9) && hourRule.isActive(atHour: 17), "时段内生效")
check(!hourRule.isActive(atHour: 8) && !hourRule.isActive(atHour: 18), "时段外不生效")
let crossRule = AppWallpaperRule(bundleID: "com.x", appName: "X", wallpaperID: a.id, activeHourStart: 22, activeHourEnd: 6)
check(crossRule.isActive(atHour: 23) && crossRule.isActive(atHour: 2), "跨夜时段生效")
check(!crossRule.isActive(atHour: 12), "跨夜时段外不生效")
check(AppWallpaperRules.matchingRules(for: "com.x", rules: [hourRule], isFullscreen: false, hour: 10).count == 1, "按时段匹配规则")
check(AppWallpaperRules.matchingRules(for: "com.x", rules: [hourRule], isFullscreen: false, hour: 20).isEmpty, "时段外不匹配")
check(hourRule.hourRangeText == "09:00–18:00", "时段文本")

print("== 秒级轮换与筛选 ==")
check(RotationInterval.tenSeconds.rawValue == 10 && RotationInterval.oneMinute.label == "每 1 分钟", "秒级轮换间隔")
check(FillFocus.allCases.contains(.auto), "焦点包含智能")
let recentItem = makeWallpaper("R")
check(LibraryAspectFilter.addedLastWeek.matches(recentItem), "最近 7 天筛选")

print("== 第 1-20 轮新增逻辑 ==")
// 场景完整配置（时间段/拼贴/填充）
let fullScene = WallpaperScene(
    name: "全套", currentWallpaperID: a.id, displayMode: .custom,
    perScreenAssignments: ["d1": a.id], followMainDisplays: [],
    rotationEnabled: true, rotationInterval: .tenSeconds, rotationOrder: .shuffle, rotationPlaylistID: pl1Full.id,
    scheduleEnabled: true, scheduleWallpapers: [.morning: a.id], schedulePlaylists: [.night: pl1Full.id],
    scheduleStartHours: [.morning: 6, .daytime: 9, .evening: 18, .night: 21],
    collageEnabled: true, collageWallpaperIDs: [a.id, b.id], fillMode: .fit, fillFocus: .auto
)
let sceneRoundTrip = try! JSONDecoder().decode(WallpaperScene.self, from: JSONEncoder().encode(fullScene))
check(sceneRoundTrip.scheduleEnabled && sceneRoundTrip.scheduleStartHours[.morning] == 6, "场景保存时间段设置")
check(sceneRoundTrip.collageEnabled && sceneRoundTrip.fillFocus == .auto, "场景保存拼贴与填充设置")
let oldScene2 = try! JSONDecoder().decode(WallpaperScene.self, from: #"{"id":"\#(UUID().uuidString)","name":"旧","displayMode":"mirror","perScreenAssignments":{},"followMainDisplays":[]}"#.data(using: .utf8)!)
check(oldScene2.scheduleEnabled == false && oldScene2.collageEnabled == false && oldScene2.fillMode == .fill, "旧场景 JSON 兼容新字段默认值")

// 秒级轮换与高星筛选
check(RotationInterval.thirtySeconds.rawValue == 30 && RotationInterval.twoMinutes.rawValue == 120, "秒级轮换值")
var rated = makeWallpaper("Rated")
rated.rating = 4
check(LibraryAspectFilter.highRated.matches(rated), "4 星及以上筛选")
rated.rating = 3
check(!LibraryAspectFilter.highRated.matches(rated), "3 星不匹配高星筛选")

// 播放列表备注与旧 JSON 兼容
let notePlaylist = Playlist(name: "P", wallpaperIDs: [a.id], note: "工作用")
let decodedNote = try! JSONDecoder().decode(Playlist.self, from: JSONEncoder().encode(notePlaylist))
check(decodedNote.note == "工作用", "播放列表备注编解码")
let oldPlaylist = try! JSONDecoder().decode(Playlist.self, from: #"{"id":"\#(UUID().uuidString)","name":"旧列表","wallpaperIDs":[],"createdAt":0}"#.data(using: .utf8)!)
check(oldPlaylist.note.isEmpty, "旧播放列表 JSON 兼容备注默认值")

// 定时任务触发标记持久化
let task = ScheduledTask(hour: 8, minute: 15, wallpaperID: a.id)
let stamp = "2026-1-1-8:15"
let triggers = [task.id: stamp]
let decodedTriggers = try! JSONDecoder().decode([UUID: String].self, from: JSONEncoder().encode(triggers))
check(decodedTriggers[task.id] == stamp, "任务触发标记编解码")
check(WallpaperRules.dueTasks([task], at: cal.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 8, minute: 15))!, calendar: cal).count == 1, "任务到点命中")

// 视频循环区间校验逻辑（与 AppState 同规则）
func normalizedLoop(start: Double?, end: Double?) -> (Double?, Double?) {
    if let start, let end, end > start { return (max(0, start), end) }
    if let end, end > 0 { return (0, end) }
    return (nil, nil)
}
check(normalizedLoop(start: 0, end: 10) == (0, 10), "循环区间正常")
check(normalizedLoop(start: 5, end: 3) == (0, 3), "起点大于终点回退为从 0 开始")
check(normalizedLoop(start: nil, end: nil) == (nil, nil), "未设置循环区间")

print("== 高星优先轮换 ==")
var star1 = makeWallpaper("S1"); star1.rating = 5
var star2 = makeWallpaper("S2"); star2.rating = 1
var star3 = makeWallpaper("S3"); star3.rating = 5
let weighted = WallpaperRules.nextWallpaper(in: [star1, star2, star3], after: star1.id, order: .ratingWeighted) { $0.first }
check(weighted?.id == star3.id, "高星优先：先选最高分且排除当前壁纸")
let weightedLow = WallpaperRules.nextWallpaper(in: [star1, star2, star3], after: star1.id, order: .ratingWeighted) { $0.last }
check(weightedLow?.id == star3.id, "高星优先：最高分组内随机（仅一张候选）")
let weightedAll = WallpaperRules.nextWallpaper(in: [star1, star3], after: star1.id, order: .ratingWeighted) { $0.first }
check(weightedAll?.id == star3.id, "高星优先：只剩最高分候选")
check(RotationOrder.ratingWeighted.label == "高星优先", "高星优先标签")

print("== 第三组 20 轮新增逻辑 ==")
// 高星优先已在前面覆盖；补充：评分排序、未分类筛选、批量评分、重复绑定检测、磁盘占用
var rateHigh = makeWallpaper("RateHigh"); rateHigh.rating = 5
var rateLow = makeWallpaper("RateLow"); rateLow.rating = 1
let sortedByRating = [rateLow, rateHigh].sorted { $0.rating > $1.rating }
check(sortedByRating.first?.id == rateHigh.id, "评分从高到低排序")
check(LibrarySort.allCases.contains(.ratingDescending), "排序包含评分降序")
let uncategorized = makeWallpaper("U")
check(uncategorized.folderName == nil, "未分类判定：无文件夹名")
func clampRating(_ v: Int) -> Int { min(5, max(0, v)) }
check(clampRating(7) == 5 && clampRating(-1) == 0 && clampRating(3) == 3, "批量评分范围裁剪")
func hasDup(_ keys: [(UInt32, UInt32)]) -> Bool {
    let mapped = keys.map { "\($0.0)-\($0.1)" }
    return Set(mapped).count != mapped.count
}
check(hasDup([(45, 0x60000), (45, 0x60000)]), "检测重复快捷键绑定")
check(!hasDup([(45, 0x60000), (11, 0x60000)]), "不同快捷键不判重")

print("== 批次 A：加载失败分类 ==")
// 超大文件阈值与降级像素
check(ImageLoader.maxFileBytes == 80 * 1024 * 1024, "超大文件阈值 80MB")
check(ImageLoader.degradedMaxPixel == 4096, "降级目标像素 4096")
// 缺失文件
let missing = ImageLoader.loadResult(url: URL(fileURLWithPath: "/tmp/deskglow-not-exist-\(UUID().uuidString).jpg"), maxPixel: 1024)
check(missing.image == nil && missing.failure == .missing, "缺失文件判定为 missing")
// 空文件
let emptyURL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("deskglow-empty-\(UUID().uuidString).jpg")
FileManager.default.createFile(atPath: emptyURL.path, contents: Data())
let empty = ImageLoader.loadResult(url: emptyURL, maxPixel: 1024)
check(empty.image == nil && empty.failure == .empty, "空文件判定为 empty")
try? FileManager.default.removeItem(at: emptyURL)
// 损坏文件（有效扩展名 + 垃圾数据）
let brokenURL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("deskglow-broken-\(UUID().uuidString).jpg")
try? Data("not-an-image".utf8).write(to: brokenURL)
let broken = ImageLoader.loadResult(url: brokenURL, maxPixel: 1024)
check(broken.image == nil, "损坏文件加载失败")
check(broken.failure == .unreadable || broken.failure == .decodeFailed, "损坏文件判定为 unreadable 或 decodeFailed")
try? FileManager.default.removeItem(at: brokenURL)
// 正常文件必须成功且不降级
let okURL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("deskglow-ok-\(UUID().uuidString).png")
if let ctx = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpaceCreateDeviceRGB(),
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
    ctx.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
    if let cg = ctx.makeImage() {
        let dest = CGImageDestinationCreateWithURL(okURL as CFURL, "public.png" as CFString, 1, nil)
        if let dest {
            CGImageDestinationAddImage(dest, cg, nil)
            CGImageDestinationFinalize(dest)
        }
    }
}
let ok = ImageLoader.loadResult(url: okURL, maxPixel: 512)
check(ok.image != nil && ok.failure == nil, "正常图片加载成功")
check(ok.degraded == false, "正常图片不标记降级")
try? FileManager.default.removeItem(at: okURL)

print("== 批次 A：状态存储与备份 ==")
let storeRoot = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("deskglow-store-\(UUID().uuidString)")
try? FileManager.default.createDirectory(at: storeRoot, withIntermediateDirectories: true)
let store = StateStore(rootURL: storeRoot)

// 首次启动：没有状态文件
if case .fresh = store.load() {
    check(true, "无状态文件判定为 fresh")
} else {
    check(false, "无状态文件判定为 fresh")
}

// 写入后可读回
var sample = PersistedState()
sample.appLanguage = "en"
sample.menuBarShowName = true
check(store.write(sample) == nil, "写入状态成功")
if case .loaded(let back) = store.load() {
    check(back.appLanguage == "en" && back.menuBarShowName, "读回状态一致")
} else {
    check(false, "读回状态一致")
}

// 损坏后从备份恢复：先造出一份有效备份，再写入损坏内容
let backupDir = storeRoot.appendingPathComponent("StateBackups", isDirectory: true)
try? FileManager.default.createDirectory(at: backupDir, withIntermediateDirectories: true)
let backupURL = backupDir.appendingPathComponent("state-\(Int(Date().timeIntervalSince1970) - 100000).json")
let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys]
try? encoder.encode(sample).write(to: backupURL)
try? Data("{ not json".utf8).write(to: store.stateURL)
if case .recovered(let recovered, let usedBackup, let quarantined) = store.load() {
    check(recovered.appLanguage == "en", "损坏后从备份恢复出正确状态")
    check(usedBackup.lastPathComponent == backupURL.lastPathComponent, "恢复使用的是指定备份")
    check(FileManager.default.fileExists(atPath: quarantined.path), "损坏文件已另存保留")
    // 新增：恢复成功后必须立即写回 state.json，磁盘上不再残留损坏内容
    if case .loaded(let backAfterRecover) = store.load() {
        check(backAfterRecover.appLanguage == "en", "损坏恢复已立即写回 state.json，二次读取为有效配置")
    } else {
        check(false, "损坏恢复已立即写回 state.json，二次读取为有效配置")
    }
} else {
    check(false, "损坏后从备份恢复出正确状态")
}

// 同一秒内二次损坏隔离不会覆盖前一次的隔离文件
try? Data("corrupt-again".utf8).write(to: store.stateURL)
let outcomeAgain = store.load()
if case .recovered(_, _, let secondQuarantined) = outcomeAgain {
    let firstQuarantinedName = store.stateURL.deletingLastPathComponent().lastPathComponent
    _ = firstQuarantinedName
    let allQuarantines = (try? FileManager.default.contentsOfDirectory(atPath: storeRoot.path).filter { $0.hasPrefix("state.corrupt-") }) ?? []
    check(allQuarantines.count >= 2 && FileManager.default.fileExists(atPath: secondQuarantined.path), "同一秒多次损坏隔离文件名不冲突")
} else {
    check(false, "同一秒多次损坏隔离文件名不冲突")
}

// 没有备份时：保留现场并使用默认状态
let lonelyRoot = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("deskglow-lonely-\(UUID().uuidString)")
try? FileManager.default.createDirectory(at: lonelyRoot, withIntermediateDirectories: true)
let lonely = StateStore(rootURL: lonelyRoot)
try? Data("garbage".utf8).write(to: lonely.stateURL)
if case .corrupt(let quarantined) = lonely.load() {
    check(FileManager.default.fileExists(atPath: quarantined.path), "无备份时损坏文件仍被保留")
} else {
    check(false, "无备份时损坏文件仍被保留")
}

// 备份上限：连续写入多次后备份数量不超过 maxBackups
let capRoot = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("deskglow-cap-\(UUID().uuidString)")
try? FileManager.default.createDirectory(at: capRoot, withIntermediateDirectories: true)
let capStore = StateStore(rootURL: capRoot, maxBackups: 3)
check(capStore.write(sample) == nil, "首次写入成功")
let capDir = capRoot.appendingPathComponent("StateBackups", isDirectory: true)
try? FileManager.default.createDirectory(at: capDir, withIntermediateDirectories: true)
for offset in [900000, 800000, 700000, 600000, 500000] {
    let url = capDir.appendingPathComponent("state-\(offset).json")
    try? encoder.encode(sample).write(to: url)
}
let beforeWrite = Int(Date().timeIntervalSince1970)
check(capStore.write(sample) == nil, "二次写入成功")
let kept = capStore.backups().map { StateStore.timestampForTest(of: $0) }
check(capStore.backups().count <= 3, "备份数量不超过上限")
check(kept.first ?? 0 >= beforeWrite, "最新备份是本次写入生成的")
check(!kept.contains(500000), "最旧的备份已被淘汰")

// 导入前安全备份：纳入列表、时间戳解析正确、不干扰自动备份节流与上限
let nowRef = Date()
let impB1 = capStore.writeBackup(sample, prefix: "state-import", date: nowRef.addingTimeInterval(-200))
let impB2 = capStore.writeBackup(sample, prefix: "state-import", date: nowRef.addingTimeInterval(-100))
check(impB1 != nil && impB2 != nil, "导入前安全备份写入成功")
if let b1 = impB1 {
    check(StateStore.timestamp(of: b1) == Int(nowRef.addingTimeInterval(-200).timeIntervalSince1970), "state-import 文件名时间戳解析正确")
    check(StateStore.isImportBackup(b1), "isImportBackup 识别导入前安全备份")
}
// 紧接着写正式状态：最近的新自动备份刚生成不久（30 分钟节流内），若导入前安全备份错误参与节流则会误判；反之应正常通过节流且保留 2 份安全备份
let beforeAutoWriteTs = Int(nowRef.timeIntervalSince1970) - 60 * 40
let oldAutoURL = capDir.appendingPathComponent("state-\(beforeAutoWriteTs).json")
try? encoder.encode(sample).write(to: oldAutoURL)
_ = capStore.write(sample)
check(capStore.backups().contains(where: { $0.lastPathComponent == impB1?.lastPathComponent }), "导入前安全备份出现在配置恢复列表中")
check(capStore.backups().filter { StateStore.isImportBackup($0) }.count == 2, "自动备份轮换不删除导入前安全备份")

// 日期双格式兼容：默认时间戳与 ISO8601 字符串都能解码
let isoEncoder = JSONEncoder()
isoEncoder.dateEncodingStrategy = .iso8601
if let isoData = try? isoEncoder.encode(sample) {
    check(StateStore.decodeState(from: isoData)?.appLanguage == sample.appLanguage, "ISO8601 日期字符串配置可解码")
    let mixedData = try! JSONSerialization.data(withJSONObject: [
        "appLanguage": "en",
        "wallpapers": [[
            "id": UUID().uuidString,
            "name": "MixedDate",
            "url": "file:///tmp/mixed.jpg",
            "kind": "image",
            "dateAdded": "2026-12-25T08:30:00.123Z"
        ]]
    ])
    check(StateStore.decodeState(from: mixedData)?.wallpapers.first?.name == "MixedDate", "含小数秒 ISO8601 日期的壁纸配置可解码")
} else {
    check(false, "ISO8601 日期字符串配置可编码")
}

do {
    check(StateStore.decodeState(from: Data("{}".utf8)) == nil, "空对象不能覆盖有效配置")
    check(StateStore.decodeState(from: Data(#"{"format":"other","state":{}}"#.utf8)) == nil, "错误的配置外壳不能被当作旧版配置")
    var duplicate = a
    duplicate.rating = 100
    duplicate.tags = [" rain ", "Rain", ""]
    var malformed = PersistedState()
    malformed.wallpapers = [duplicate, a, b]
    malformed.videoVolume = 4
    malformed.showDockIcon = false
    malformed.showInMenuBar = false
    malformed.playlists = [Playlist(name: "Order", wallpaperIDs: [b.id, a.id, b.id])]
    let normalized = StateStore.decodeState(from: try! encoder.encode(malformed))
    check(normalized?.wallpapers.map(\.id) == [a.id,b.id], "重复壁纸标识不会导致索引构建崩溃")
    check(normalized?.wallpapers.first?.rating == 5 && normalized?.wallpapers.first?.tags == ["rain"], "恢复时规范化标签和评分")
    check(normalized?.playlists.first?.wallpaperIDs == [b.id,a.id], "重复列表项按首次出现的位置去重")
    check(normalized?.videoVolume == 1 && normalized?.showInMenuBar == true, "限制音量并保留至少一个打开应用的入口")
    let sameSecond = (0..<8).compactMap { _ in capStore.writeBackup(sample, date: nowRef) }
    check(Set(sameSecond).count == 8, "同一秒重复恢复不会覆盖安全备份")
    let imports = capStore.backups().filter(StateStore.isImportBackup)
    check(imports.map(\.lastPathComponent) == sameSecond.suffix(StateStore.maxImportBackups).reversed().map(\.lastPathComponent), "同秒备份也按先后排序并保留最新 5 份")
}

// 跨实例并发写入压测：多个独立 StateStore 实例并发写同一目录
let concurrentRoot = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("deskglow-concurrent-\(UUID().uuidString)")
try? FileManager.default.createDirectory(at: concurrentRoot, withIntermediateDirectories: true)
let stores = (0..<6).map { _ in StateStore(rootURL: concurrentRoot) }
let lock = NSLock()
var writeErrors = 0
DispatchQueue.concurrentPerform(iterations: 36) { i in
    var s = PersistedState()
    s.appLanguage = i % 2 == 0 ? "en" : "zh-Hans"
    s.menuBarShowName = i % 3 == 0
    let err = stores[i % stores.count].write(s)
    if err != nil {
        lock.lock(); writeErrors += 1; lock.unlock()
    }
}
let leftoverTmp = ((try? FileManager.default.contentsOfDirectory(atPath: concurrentRoot.path)) ?? []).filter { $0.hasSuffix(".tmp") }
check(writeErrors == 0, "并发跨实例写入 36 次零失败（独立临时文件不互相覆盖）")
check(leftoverTmp.isEmpty, "并发写入后无残留临时文件")
if case .loaded = StateStore(rootURL: concurrentRoot).load() {
    check(true, "并发写入后正式状态文件可正常解码")
} else {
    check(false, "并发写入后正式状态文件可正常解码")
}
try? FileManager.default.removeItem(at: concurrentRoot)

// 清空：状态与备份一并删除
store.clearAll()
check(!FileManager.default.fileExists(atPath: store.stateURL.path), "清空后状态文件删除")
check(!FileManager.default.fileExists(atPath: store.backupDirectory.path), "清空后备份目录删除")

try? FileManager.default.removeItem(at: storeRoot)
try? FileManager.default.removeItem(at: lonelyRoot)
try? FileManager.default.removeItem(at: capRoot)

print("== 批次 B：图像调节 ==")
let neutralAdj = WallpaperAdjustment.neutral
check(neutralAdj.isNeutral, "默认调节为中性")
check(neutralAdj.kelvin == 6500, "中性色温 6500K")
let extreme = WallpaperAdjustment(brightness: 5, contrast: -2, saturation: 10, temperature: 500, blur: 100).normalized
check(extreme.brightness == 0.3, "亮度裁剪到上限 0.3")
check(extreme.contrast == 0.5, "对比度裁剪到下限 0.5")
check(extreme.saturation == 2, "饱和度裁剪到上限 2")
check(extreme.temperature == 50, "色温裁剪到上限 50")
check(extreme.blur == 24, "模糊裁剪到上限 24")
check(extreme.kelvin <= 8500, "kelvin 不超过上限 8500")
let cold = WallpaperAdjustment(temperature: -50).normalized
check(cold.kelvin < 6500 && cold.kelvin >= 3800, "冷色调低于 6500K 且不低于下限")
// Codable 兼容：旧 JSON 无字段
let adjJson = "{}".data(using: .utf8)!
let adjDecoded = try? JSONDecoder().decode(WallpaperAdjustment.self, from: adjJson)
check(adjDecoded?.isNeutral == true, "空 JSON 解码为中性")
// 场景保存调节参数
var adjScene = WallpaperScene(name: "NightSoft", currentWallpaperID: nil, displayMode: .mirror, perScreenAssignments: [:], followMainDisplays: [])
adjScene.adjustment = WallpaperAdjustment(brightness: -0.1, blur: 6)
let adjRoundTrip = try? JSONDecoder().decode(WallpaperScene.self, from: JSONEncoder().encode(adjScene))
check(adjRoundTrip?.adjustment.blur == 6, "场景持久化图像调节参数")
let oldSceneData = try? JSONSerialization.jsonObject(with: JSONEncoder().encode(adjScene)) as? [String: Any]
if var dict = oldSceneData {
    dict.removeValue(forKey: "adjustment")
    if let data = try? JSONSerialization.data(withJSONObject: dict),
       let decoded = try? JSONDecoder().decode(WallpaperScene.self, from: data) {
        check(decoded.adjustment.isNeutral, "旧场景 JSON 缺少调节字段时回退中性")
    } else {
        check(false, "旧场景 JSON 缺少调节字段时回退中性")
    }
}


print("== 批次 B：壁纸库健康检查 ==")
check(LibraryHealth.defaultMaxImageBytes == Int64(ImageLoader.maxFileBytes), "健康检查阈值与 ImageLoader 一致")
check(LibraryHealth.classify(kind: .image, fileExists: false, fileSize: 0, canDecode: false) == .missing, "缺失文件识别")
check(LibraryHealth.classify(kind: .image, fileExists: true, fileSize: 0, canDecode: false) == .emptyFile, "空文件识别")
check(LibraryHealth.classify(kind: .image, fileExists: true, fileSize: 1024, canDecode: false) == .unreadable, "损坏图片识别")
check(LibraryHealth.classify(kind: .video, fileExists: true, fileSize: 1024, canDecode: false) == .videoUnreadable, "损坏视频识别")
let oversize = ImageLoader.maxFileBytes * 2
check(LibraryHealth.classify(kind: .image, fileExists: true, fileSize: Int64(oversize), canDecode: true) == .oversized, "超大图片识别")
check(LibraryHealth.classify(kind: .image, fileExists: true, fileSize: 1024, canDecode: true) == nil, "正常图片健康")

let asyncDone = DispatchSemaphore(value: 0)
Task {
    let wMiss = makeWallpaper("Missing")
    let wBad = makeWallpaper("Corrupt")
    let wBig = makeWallpaper("Oversized")
    let wOK = makeWallpaper("Fine")
    let report = await LibraryHealth.inspect(
        wallpapers: [wMiss, wBad, wBig, wOK],
        fileExists: { $0 != wMiss.url },
        fileSize: { $0 == wBig.url ? Int64(oversize) : 1024 },
        decodeProbe: { item in item.id != wBad.id }
    )
    check(report.totalChecked == 4, "检查统计总数正确")
    check(report.issues.count == 3, "发现 3 个异常项")
    check(!report.isHealthy, "含异常时 isHealthy 为 false")
    check(report.removableIDs.count == 3, "可移除的异常项数量正确")
    do { try await checkLibraryFiles() } catch { check(false, "文件测试异常 \(error)") }
    asyncDone.signal()
}
while asyncDone.wait(timeout: .now()) == .timedOut {
    RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.05))
}

print("== 批次 B：播放列表拖拽排序 ==")
let orderIDs = [a.id, b.id, c.id]
check(WallpaperRules.movingPlaylistWallpaper(orderIDs, id: c.id, to: 0) == [c.id, a.id, b.id], "移到最前")
check(WallpaperRules.movingPlaylistWallpaper(orderIDs, id: a.id, to: 2) == [b.id, c.id, a.id], "后移到指定位置")
check(WallpaperRules.movingPlaylistWallpaper(orderIDs, id: b.id, to: 0) == [b.id, a.id, c.id], "前移一位")
check(WallpaperRules.movingPlaylistWallpaper(orderIDs, id: a.id, to: -5) == [a.id, b.id, c.id], "负数下标裁剪为 0")
check(WallpaperRules.movingPlaylistWallpaper(orderIDs, id: c.id, to: 99) == [a.id, b.id, c.id], "越界下标裁剪到末尾")
let missingID = UUID()
check(WallpaperRules.movingPlaylistWallpaper(orderIDs, id: missingID, to: 0) == orderIDs, "不存在的 ID 不改变顺序")
check(WallpaperRules.movingPlaylistWallpaper([], id: a.id, to: 0).isEmpty, "空列表移动安全")

print("== 批次 C：主色调与色系筛选 ==")
check(ColorFamily.classify(r: 230, g: 30, b: 30) == .red, "纯红归为红色系")
check(ColorFamily.classify(r: 240, g: 130, b: 20) == .orange, "橙色归类正确")
check(ColorFamily.classify(r: 140, g: 90, b: 40) == .brown, "暗橙黄归为棕色")
check(ColorFamily.classify(r: 240, g: 230, b: 60) == .yellow, "黄色归类正确")
check(ColorFamily.classify(r: 30, g: 180, b: 70) == .green, "绿色归类正确")
check(ColorFamily.classify(r: 20, g: 190, b: 200) == .cyan, "青色归类正确")
check(ColorFamily.classify(r: 30, g: 80, b: 220) == .blue, "蓝色归类正确")
check(ColorFamily.classify(r: 140, g: 50, b: 210) == .purple, "紫色归类正确")
check(ColorFamily.classify(r: 245, g: 150, b: 185) == .pink, "浅紫红归为粉色")
check(ColorFamily.classify(r: 245, g: 245, b: 245) == .white, "高亮低饱和归为白色")
check(ColorFamily.classify(r: 15, g: 15, b: 18) == .black, "低明度低饱和归为黑色")
check(ColorFamily.classify(r: 130, g: 132, b: 134) == .gray, "中灰归为灰色")
check(ColorFamily.resolve(hex: "#2048D8", rawFamily: nil) == .blue, "仅有 HEX 时自动推导色系")
check(ColorFamily.resolve(hex: nil, rawFamily: ColorFamily.green.rawValue) == .green, "优先使用持久化的色系枚举")
check(DominantColor.parseHex("#3A7BD5")?.r != nil, "合法 HEX 可解析")
check(DominantColor.parseHex("xyz") == nil, "非法 HEX 返回 nil")

// 蓝色像素占多数、少量白色高光：主色应是蓝色而不是浑浊均值
let bluePixels = Array(repeating: (r: 20, g: 90, b: 220), count: 80)
    + Array(repeating: (r: 245, g: 245, b: 245), count: 15)
    + Array(repeating: (r: 230, g: 30, b: 30), count: 5)
let blueResult = DominantColor.analyze(pixels: bluePixels)
check(blueResult?.family == .blue, "聚类投票选出多数蓝色系而非灰化均值")
check(blueResult?.hex == DominantColor.hexString(r: 20, g: 90, b: 220), "主色 HEX 为胜出桶均值")
check(DominantColor.analyze(pixels: []) == nil, "空像素输入安全返回 nil")

var cBlue = makeWallpaper("BlueSky")
cBlue.dominantColorHex = blueResult?.hex
cBlue.colorFamilyRaw = blueResult?.family.rawValue
var cRed = makeWallpaper("RedSunset")
cRed.dominantColorHex = "#E61E1E"
cRed.colorFamilyRaw = ColorFamily.red.rawValue
let noColor = makeWallpaper("Plain")
let filteredBlue = ColorFamily.filter([cBlue, cRed, noColor], family: .blue)
check(filteredBlue.count == 1 && filteredBlue.first?.id == cBlue.id, "按色系筛选只返回匹配项")
// 旧 JSON 兼容：无新字段
let legacyWallpaperData = try? JSONSerialization.jsonObject(with: JSONEncoder().encode(cBlue)) as? [String: Any]
if var dict = legacyWallpaperData {
    dict.removeValue(forKey: "dominantColorHex")
    dict.removeValue(forKey: "colorFamilyRaw")
    if let data = try? JSONSerialization.data(withJSONObject: dict),
       let decoded = try? JSONDecoder().decode(Wallpaper.self, from: data) {
        check(decoded.dominantColorHex == nil && decoded.dominantColorFamily == nil, "旧壁纸 JSON 无主色字段时回退 nil")
    } else {
        check(false, "旧壁纸 JSON 无主色字段时回退 nil")
    }
}
// 脏数据 colorFamilyRaw 不合法时回退 HEX 推导
if var dict = legacyWallpaperData {
    dict["colorFamilyRaw"] = "not-a-family"
    if let data = try? JSONSerialization.data(withJSONObject: dict),
       let decoded = try? JSONDecoder().decode(Wallpaper.self, from: data) {
        check(decoded.dominantColorFamily == .blue, "非法色系枚举回退为按 HEX 推导")
    } else {
        check(false, "非法色系枚举回退为按 HEX 推导")
    }
}

print("== 批次 C：视频循环淡入淡出 ==")
check(VideoLoopTransitionPlan.clampedDuration(0.01) == 0.2, "过渡时长低于下限被裁剪为 0.2s")
check(VideoLoopTransitionPlan.clampedDuration(99) == 2.5, "过渡时长高于上限被裁剪为 2.5s")
let planEnabled = VideoLoopTransitionPlan(enabled: true, duration: 1.0)
let schedule = planEnabled.schedule(loopStart: 2, loopEnd: 10, videoDuration: 12, currentSeconds: 5)
check(schedule?.triggerAt == 9.0 && schedule?.nextStart == 2.0, "自定义区间在终点前 1 秒开始叠化并跳回区间起点")
check(planEnabled.schedule(loopStart: 0, loopEnd: nil, videoDuration: 20, currentSeconds: 18)?.triggerAt == 19.0, "整段循环使用视频时长作为终点")
let planDisabled = VideoLoopTransitionPlan(enabled: false, duration: 1.0)
check(planDisabled.schedule(loopStart: 0, loopEnd: 10, videoDuration: 12, currentSeconds: 5) == nil, "关闭过渡时不生成叠化计划")
let tinyRange = VideoLoopTransitionPlan(enabled: true, duration: 1.0).schedule(loopStart: 0, loopEnd: 0.5, videoDuration: 12, currentSeconds: 0.1)
check(tinyRange == nil, "过短循环区间回退不叠化")
let shortRange = VideoLoopTransitionPlan(enabled: true, duration: 2.5).schedule(loopStart: 0, loopEnd: 2, videoDuration: 12, currentSeconds: 0.2)
check(shortRange != nil && shortRange!.triggerAt < 2.0, "短区间自动缩短叠化时长")
let opacityMid = VideoLoopTransitionPlan.opacity(progress: 0.25)
check(abs(Double(opacityMid.outgoing) - 0.75) < 0.001 && abs(Double(opacityMid.incoming) - 0.25) < 0.001, "叠化透明度随进度线性互补")

print("== 批次 C：EDR/HDR 与色彩空间策略 ==")
check(HDRPolicy(preference: .automatic, screenSupportsEDR: false, contentHasHDRHeadroom: true).layerMode == .standard, "非 EDR 屏幕强制标准动态范围")
check(HDRPolicy(preference: .sdr, screenSupportsEDR: true, contentHasHDRHeadroom: true).layerMode == .standard, "用户选择 SDR 时即使 HDR 内容也压制为 SDR")
check(HDRPolicy(preference: .automatic, screenSupportsEDR: true, contentHasHDRHeadroom: false).layerMode == .standard, "普通 SDR 图片不盲目开启 EDR 避免过曝")
check(HDRPolicy(preference: .automatic, screenSupportsEDR: true, contentHasHDRHeadroom: true).layerMode == .constrainedHigh, "HDR 内容 + EDR 屏 + 自动模式启用 constrainedHigh")
check(HDRPolicy.shouldUseWideColor(colorSpaceName: "kCGColorSpaceDisplayP3", hasExtendedRange: false), "识别 Display P3 广色域")
check(HDRPolicy.shouldUseWideColor(colorSpaceName: "kCGColorSpaceSRGB", hasExtendedRange: false) == false, "sRGB 不标为广色域")
check(HDRPolicy.clampedHeadroom(999) == 16.0, "headroom 上限保护")

// MARK: - 批次 D：键盘焦点与导航策略（D1）

do {
    print("== 批次 D：键盘焦点与导航策略 ==")
    typealias K = KeyboardNavigationPolicy

    // 自适应列数计算
    check(K.columnCount(availableWidth: 200, minimumItemWidth: 228, spacing: 16) == 1, "窄窗口单列")
    check(K.columnCount(availableWidth: 472, minimumItemWidth: 228, spacing: 16) == 2, "472pt 宽度两列")
    check(K.columnCount(availableWidth: 716, minimumItemWidth: 228, spacing: 16) == 3, "716pt 宽度三列")

    let base = K.Context(
        isLibrarySection: true,
        isMainWindowKey: true,
        hasOpenSheetOrModal: false,
        hasOpenMenu: false,
        hasModifiers: false,
        responder: .canvas,
        itemCount: 10,
        columnCount: 3,
        selectedIndex: 4
    )

    // 画布无修饰键方向键导航
    check(K.action(forKeyCode: K.rightArrowKeyCode, modifiers: [], context: base) == .select(index: 5), "右方向键右移一位")
    check(K.action(forKeyCode: K.upArrowKeyCode, modifiers: [], context: base) == .select(index: 1), "上方向键按 3 列上移一行")
    check(K.action(forKeyCode: K.spaceKeyCode, modifiers: [], context: base) == .previewSelection, "空格预览选中壁纸")
    check(K.action(forKeyCode: K.returnKeyCode, modifiers: [], context: base) == .applySelection, "回车应用选中壁纸")

    // 文本输入状态：方向键、空格、回车绝不拦截
    var textCtx = base
    textCtx.responder = .textInput
    textCtx.isSearchFocused = true
    check(K.action(forKeyCode: K.spaceKeyCode, modifiers: [], context: textCtx) == .passThrough, "输入框内空格正常输入不弹预览")
    check(K.action(forKeyCode: K.leftArrowKeyCode, modifiers: [], context: textCtx) == .passThrough, "输入框内左方向键移动光标")
    check(K.action(forKeyCode: K.returnKeyCode, modifiers: [], context: textCtx) == .passThrough, "输入框内回车不应用壁纸")
    check(K.action(forKeyCode: K.escapeKeyCode, modifiers: [], context: textCtx) == .clearSearchAndUnfocus, "搜索框内 Esc 清空并释放焦点")

    // 按钮焦点：空格触发按钮本身
    var btnCtx = base
    btnCtx.responder = .buttonLike
    check(K.action(forKeyCode: K.spaceKeyCode, modifiers: [], context: btnCtx) == .passThrough, "按钮聚焦时空格触发按钮")
    check(K.action(forKeyCode: K.rightArrowKeyCode, modifiers: [], context: btnCtx) == .select(index: 5), "按钮聚焦时左右键仍可切换选中")

    // 下拉框/滑杆/分段选择器：方向键交还控件
    var pickCtx = base
    pickCtx.responder = .arrowConsumingControl
    check(K.action(forKeyCode: K.rightArrowKeyCode, modifiers: [], context: pickCtx) == .passThrough, "选择器聚焦时方向键交还控件")

    // 弹窗打开 / 非壁纸库 / 非主窗口 / 菜单打开
    var modalCtx = base
    modalCtx.hasOpenSheetOrModal = true
    check(K.action(forKeyCode: K.spaceKeyCode, modifiers: [], context: modalCtx) == .passThrough, "Sheet 打开时不响应空格预览")
    check(K.action(forKeyCode: K.rightArrowKeyCode, modifiers: [], context: modalCtx) == .passThrough, "Sheet 打开时不响应方向键")

    var otherSec = base
    otherSec.isLibrarySection = false
    check(K.action(forKeyCode: K.rightArrowKeyCode, modifiers: [], context: otherSec) == .passThrough, "非壁纸库页面不拦截方向键")

    var bgWin = base
    bgWin.isMainWindowKey = false
    check(K.action(forKeyCode: K.spaceKeyCode, modifiers: [], context: bgWin) == .passThrough, "主窗口非 Key Window 时不拦截按键")

    // ⌘F 聚焦搜索
    var cmdCtx = base
    cmdCtx.hasModifiers = false
    check(K.action(forKeyCode: K.findFKeyCode, modifiers: [.command], context: cmdCtx) == .focusSearch, "⌘F 聚焦搜索框")
    cmdCtx.responder = .textInput
    check(K.action(forKeyCode: K.findFKeyCode, modifiers: [.command], context: cmdCtx) == .focusSearch, "输入中 ⌘F 同样聚焦搜索框")

    // 空列表与边界下标
    var emptyCtx = base
    emptyCtx.itemCount = 0
    emptyCtx.selectedIndex = nil
    check(K.action(forKeyCode: K.rightArrowKeyCode, modifiers: [], context: emptyCtx) == .passThrough, "空列表方向键不处理")
    check(K.action(forKeyCode: K.spaceKeyCode, modifiers: [], context: base) == .previewSelection, "有效选中下标可预览")
    var nilSel = base
    nilSel.selectedIndex = nil
    check(K.action(forKeyCode: K.spaceKeyCode, modifiers: [], context: nilSel) == .passThrough, "无选中项时空格不弹空白预览")
    check(K.action(forKeyCode: K.rightArrowKeyCode, modifiers: [], context: nilSel) == .select(index: 0), "无选中项时右方向键选中第一张")
}

// MARK: - 批次 D：缩略图缓存回收策略（D3）

do {
    print("== 批次 D：缩略图缓存回收策略 ==")
    typealias C = CacheMaintenancePolicy
    let now = Date(timeIntervalSince1970: 1_700_000_000)

    let id1 = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
    let id2 = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
    let id3 = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!
    let idOrphan = UUID(uuidString: "99999999-9999-9999-9999-999999999999")!
    func fn(_ u: UUID) -> String { "\(u.uuidString).jpg" }
    let mb100 = Int64(100 * 1024 * 1024)

    // 文件名解析
    check(C.parseWallpaperID(from: fn(id1)) == id1, "标准 UUID.jpg 文件名解析成功")
    check(C.parseWallpaperID(from: ".DS_Store") == nil, "忽略 .DS_Store")
    check(C.parseWallpaperID(from: "temp.jpg") == nil, "忽略非 UUID 命名的临时 jpg")
    check(C.parseWallpaperID(from: fn(id1).replacingOccurrences(of: ".jpg", with: ".png")) == nil, "忽略非 jpg 扩展名")

    // 上限裁剪
    check(C.clampedLimitMB(10) == 128, "容量下限裁剪为 128MB")
    check(C.clampedLimitMB(99999) == 4096, "容量上限裁剪为 4096MB")

    // 孤立文件清理，不受 validIDs 影响
    let entries1 = [
        C.Entry(fileName: fn(id1), byteSize: mb100, lastUsedAt: now.addingTimeInterval(-100)),
        C.Entry(fileName: fn(idOrphan), byteSize: mb100, lastUsedAt: now)
    ]
    let p1 = C.makePlan(entries: entries1, validIDs: [id1], limitMB: 512)
    check(p1.orphanNames == [fn(idOrphan)] && p1.evictedNames.isEmpty, "孤立缓存被清理且有效缓存保留")
    check(p1.remainingBytes == mb100, "孤立清理后剩余字节正确")

    // 关闭孤立清理时保留孤立缓存
    let p1b = C.makePlan(entries: entries1, validIDs: [id1], limitMB: 512, removeOrphans: false)
    check(p1b.removedNames.isEmpty, "关闭孤立清理时保留孤立文件")

    // LRU 淘汰到低水位线（512MB * 0.85 = 435.2MB）-> 淘汰 2 个 100MB 的（剩 300MB < 435.2MB）
    let entriesLRU = [
        C.Entry(fileName: fn(id1), byteSize: mb100, lastUsedAt: now.addingTimeInterval(-300)),
        C.Entry(fileName: fn(id2), byteSize: mb100, lastUsedAt: now.addingTimeInterval(-200)),
        C.Entry(fileName: fn(id3), byteSize: mb100, lastUsedAt: now.addingTimeInterval(-100)),
        C.Entry(fileName: fn(idOrphan), byteSize: mb100, lastUsedAt: now.addingTimeInterval(-50)),
        C.Entry(fileName: fn(UUID()), byteSize: mb100, lastUsedAt: now)
    ]
    let pLRU = C.makePlan(entries: entriesLRU, validIDs: [id1, id2, id3], limitMB: 512)
    check(pLRU.orphanNames.count == 2, "两个非库内 ID 的孤立缩略图被识别")
    check(pLRU.evictedNames.isEmpty, "清理孤立后剩 300MB 低于上限不再触发 LRU")
    check(pLRU.remainingBytes == 3 * mb100, "LRU 后剩余 3 个有效缓存")

    // 真正超容量触发 LRU：5 个有效 150MB = 750MB > 512MB，淘汰最旧的直到 <= 435.2MB（删 3 个剩 2 个 = 300MB）
    let extra1 = UUID(), extra2 = UUID(), extra3 = UUID(), extra4 = UUID(), extra5 = UUID()
    let bigList = [
        C.Entry(fileName: fn(extra1), byteSize: 150 * 1024 * 1024, lastUsedAt: now.addingTimeInterval(-500)),
        C.Entry(fileName: fn(extra2), byteSize: 150 * 1024 * 1024, lastUsedAt: now.addingTimeInterval(-400)),
        C.Entry(fileName: fn(extra3), byteSize: 150 * 1024 * 1024, lastUsedAt: now.addingTimeInterval(-300)),
        C.Entry(fileName: fn(extra4), byteSize: 150 * 1024 * 1024, lastUsedAt: now.addingTimeInterval(-200)),
        C.Entry(fileName: fn(extra5), byteSize: 150 * 1024 * 1024, lastUsedAt: now.addingTimeInterval(-100))
    ]
    let validBig: Set<UUID> = [extra1, extra2, extra3, extra4, extra5]
    let pBig = C.makePlan(entries: bigList, validIDs: validBig, protectedIDs: [extra1], limitMB: 512)
    check(pBig.evictedNames == [fn(extra2), fn(extra3), fn(extra4)] && pBig.evictedNames.contains(fn(extra1)) == false, "LRU 优先淘汰最旧项且保护当前桌面壁纸")
    check(pBig.remainingBytes == 300 * 1024 * 1024, "LRU 回滞到低水位以下")

    // 非标准文件不计入配额也不删除
    let pIgnore = C.makePlan(entries: [C.Entry(fileName: "keep.txt", byteSize: 5 * 1024 * 1024 * 1024, lastUsedAt: now)], validIDs: [], limitMB: 128)
    check(pIgnore.removedNames.isEmpty && pIgnore.totalBytesBefore == 0, "非 UUID.jpg 文件绝不触碰")

    // 持久化兼容：旧 state.json 没有缩略图回收字段时使用默认值
    let oldJson = Data("{\"appLanguage\":\"system\"}".utf8)
    let decoded = try! JSONDecoder().decode(PersistedState.self, from: oldJson)
    check(decoded.thumbnailCacheAutoCleanEnabled == true && decoded.thumbnailCacheLimitMB == 512 && decoded.thumbnailCacheRemoveOrphans == true, "旧配置缺少缓存回收字段时回退默认值")

    var customState = PersistedState()
    customState.thumbnailCacheLimitMB = 1024
    customState.thumbnailCacheAutoCleanEnabled = false
    let roundTrip = try! JSONDecoder().decode(PersistedState.self, from: try! JSONEncoder().encode(customState))
    check(roundTrip.thumbnailCacheLimitMB == 1024 && roundTrip.thumbnailCacheAutoCleanEnabled == false, "缓存回收设置编码往返一致")
    let partial = p1.filteringSucceeded([], entries: entries1)
    check(partial.orphanNames.isEmpty && partial.orphanBytes == 0 && partial.remainingBytes == 2 * mb100, "部分删除失败时字节统计按实际成功数回算")
}

// MARK: - 批次 D：登录界面壁纸可行性边界（D4）

do {
    print("== 批次 D：登录界面壁纸公开 API 边界 ==")
    typealias G = LoginScreenWallpaperGuide
    check(G.hasDirectPublicLoginWindowAPI == false, "不存在直接修改登录窗口的公开 API")
    check(G.isPubliclySupported(.publicDesktopSync), "公开桌面壁纸同步为支持路径")
    check(G.isPubliclySupported(.openSystemSettingsWallpaper), "打开系统墙纸设置为支持路径")
    check(G.isPubliclySupported(.exportStillImage), "导出静态封面帧为支持路径")
    check(G.isPubliclySupported(.privateAdminPngOverride) == false, "私有 admin.png 覆盖被明确排除")
    check(G.requiresStillExport(for: .video) == true, "视频壁纸需先导出静态封面帧")
    check(G.requiresStillExport(for: .image) == false, "静态图片可直接用于系统桌面")
    check(G.wallpaperSettingsURLStrings.first?.hasPrefix("x-apple.systempreferences:") == true, "使用公开系统设置 URL Scheme")
    check(G.isValidImageExtension("PNG") && G.isValidImageExtension("heic") && !G.isValidImageExtension("mp4"), "图像扩展名校验正确")
}

do {
    print("== 数据边界与批量处理 ==")
    check(!HotKeyBinding(keyCode: 2, modifiers: 0).isValid, "无修饰键的热键无效")
    check(!HotKeyBinding(keyCode: 1, modifiers: UInt32(shiftKey)).isValid, "避免全局劫持 Shift 大写输入")
    check(!HotKeyBinding(keyCode: 30000, modifiers: UInt32(cmdKey)).isValid, "无效的键码不注册")
    check(HotKeyBinding.randomDefault.isValid, "默认组合有效")
    let badHotKeys = Data(#"{"hotKeyEnabled":true,"nextHotKey":{"keyCode":10,"modifiers":0}}"#.utf8)
    let hotState = StateStore.decodeState(from: badHotKeys)
    check(hotState?.nextHotKey == .nextDefault && hotState?.hotKeyEnabled == false, "导入无效热键时禁用并恢复有效组合")
    let badLoop = Data(#"{"videoLoopStart":-4,"videoLoopEnd":-1}"#.utf8)
    check(StateStore.decodeState(from: badLoop)?.videoLoopEnd == nil, "异常视频循环范围回退整段")
    let range = VideoLoopTransitionPlan.playbackRange(loopStart: 4, loopEnd: 10, videoDuration: 2.5)
    check(range?.start == 0 && range?.end == 2.5, "短于区间起点的视频回退整段")
    let short = VideoLoopTransitionPlan.playbackRange(loopStart: 0.1, loopEnd: 0.3, videoDuration: 6)
    check(short?.start == 0.1 && short?.end == 0.3, "短片段仍可硬切")
    let duplicateVideo = makeWallpaper("clip", width: 1920, height: 1080, kind: .video)
    check(WallpaperRules.suspectedDuplicates(in: [dup1, duplicateVideo]).isEmpty, "查重不混合图片和视频")
    var pairA = makeWallpaper("1"), pairB = makeWallpaper("2"), pairC = makeWallpaper("3")
    pairA.fileSize = 980
    pairB.fileSize = 1000
    pairC.fileSize = 1020
    let groups = WallpaperRules.suspectedDuplicates(in: [pairA, pairB, pairC])
    check(groups.count == 1 && groups[pairA.id] == [pairB.id], "2% 边界准确，链式相似不会重复列出同一文件")
    let huge = (0..<10_000).map { makeWallpaper("Large-\($0)") }
    let hugeGroups = WallpaperRules.suspectedDuplicates(in: huge)
    check(hugeGroups.count == 1 && hugeGroups[huge[0].id]?.count == 9999, "一万条同规格记录只构成一个组，无两两引用")
    let high = WallpaperRules.countingUsage([a.id: WallpaperUsage(count: Int.max)], wallpaperID: a.id)
    check(high[a.id]?.count == Int.max, "极端次数记录不会加一溢出")
}

if failures > 0 {
    print("✗ \(failures) / \(checks) 项检查未通过")
    exit(1)
}
print("✓ \(checks) 项逻辑检查全部通过")
