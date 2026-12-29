import Foundation
import CoreSpotlight
import UniformTypeIdentifiers

/// 把壁纸索引到「聚焦搜索」：可按名称/标签搜索到壁纸，选中后在 DeskGlow 中打开预览。
enum SpotlightIndexer {
    static let domain = "com.deskglow.app.wallpapers"
    private static let queue = DispatchQueue(label: "DeskGlow.Spotlight", qos: .utility)

    static func index(_ wallpapers: [Wallpaper]) {
        guard !wallpapers.isEmpty else { return }
        queue.async {
            // 批量导入与标签编辑不在主线程为每张图片创建 Spotlight 对象。
            for offset in stride(from: 0, to: wallpapers.count, by: 200) {
                autoreleasepool {
                    let end = min(offset + 200, wallpapers.endIndex)
                    let items = wallpapers[offset..<end].map(searchableItem)
                    CSSearchableIndex.default().indexSearchableItems(items) { _ in }
                }
            }
        }
    }

    private static func searchableItem(_ item: Wallpaper) -> CSSearchableItem {
        let attributes = CSSearchableItemAttributeSet(contentType: item.kind == .video ? .movie : .image)
        attributes.title = item.shortName
        attributes.contentDescription = [
            item.resolutionText,
            item.tags.joined(separator: "、"),
            item.note
        ].filter { !$0.isEmpty }.joined(separator: " · ")
        let colorKeywords = item.dominantColorFamily.map { [$0.label, $0.rawValue] } ?? []
        attributes.keywords = item.tags + colorKeywords + ["DeskGlow", "壁纸"]
        attributes.thumbnailURL = item.url
        attributes.contentURL = item.url
        return CSSearchableItem(
            uniqueIdentifier: item.id.uuidString,
            domainIdentifier: domain,
            attributeSet: attributes
        )
    }

    static func remove(ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        queue.async { CSSearchableIndex.default().deleteSearchableItems(withIdentifiers: ids.map(\.uuidString)) { _ in } }
    }

    static func removeAll() {
        queue.async { CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [domain]) { _ in } }
    }

    /// 处理聚焦搜索结果：返回壁纸 ID。
    static func wallpaperID(from activity: NSUserActivity) -> UUID? {
        guard activity.activityType == CSSearchableItemActionType,
              let id = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String else { return nil }
        return UUID(uuidString: id)
    }
}
