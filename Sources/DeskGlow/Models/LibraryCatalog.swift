import Foundation

enum LibraryFilter: Hashable {
    case all
    case recent
    case favorites
    case images
    case videos
    case unused
    case folder(String)
    case tag(String)
    case color(ColorFamily)
}

/// 只读图库快照。计数一次构建，搜索文本按需生成，缓存最近一次排序/筛选的结果。
final class LibraryCatalog {
    struct Request: Equatable {
        var filter: LibraryFilter
        var query: String
        var aspect: LibraryAspectFilter
        var sort: LibrarySort
        var favorites: Set<UUID> = []
        var recent: [UUID] = []
        var referenced: Set<UUID> = []
        var language: String = "system"
    }

    let items: [Wallpaper]
    private(set) var byID: [UUID: Wallpaper] = [:]
    private(set) var folderCounts: [String: Int] = [:]
    private(set) var tagCounts: [String: Int] = [:]
    private(set) var colorCounts: [ColorFamily: Int] = [:]
    private(set) var imageCount = 0
    private(set) var folders: [String] = []
    private(set) var tags: [String] = []
    private var searchIndex: [UUID: String] = [:]
    private var cached: (request: Request, results: [Wallpaper], date: Date)?

    init(_ items: [Wallpaper]) {
        self.items = items
        byID.reserveCapacity(items.count)
        for item in items {
            byID[item.id] = item
            if item.kind == .image { imageCount += 1 }
            folderCounts[item.folderName ?? "", default: 0] += 1
            if let family = item.dominantColorFamily { colorCounts[family, default: 0] += 1 }
            for tag in item.tags {
                let key = tag.lowercased()
                if tagCounts[key] == nil { tags.append(tag) }
                tagCounts[key, default: 0] += 1
            }
        }
        folders = folderCounts.keys.filter { !$0.isEmpty }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        tags.sort { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private func searchText(_ item: Wallpaper) -> String {
        if let value = searchIndex[item.id] { return value }
        let family = item.dominantColorFamily
        let parts = [item.shortName, item.folderName ?? "", item.tags.joined(separator: " "), item.note,
                     family?.label ?? "", family?.rawValue ?? "", item.dominantColorHex ?? ""]
        let value = parts.joined(separator: " ").lowercased()
        searchIndex[item.id] = value
        return value
    }

    func results(for request: Request) -> [Wallpaper] {
        if let cached, cached.request == request,
           request.aspect != .addedLastWeek || abs(cached.date.timeIntervalSinceNow) < 60 { return cached.results }
        if cached?.request.language != request.language { searchIndex.removeAll(keepingCapacity: true) }

        let keywords = request.query.lowercased().split(whereSeparator: \.isWhitespace)
        let input = request.filter == .recent ? request.recent.compactMap { byID[$0] } : items
        var matches = input.filter { item in
            guard request.aspect.matches(item) else { return false }
            switch request.filter {
            case .all, .recent: break
            case .favorites: if !request.favorites.contains(item.id) { return false }
            case .images: if item.kind != .image { return false }
            case .videos: if item.kind != .video { return false }
            case .unused: if request.referenced.contains(item.id) { return false }
            case .folder(let name): if (item.folderName ?? "") != name { return false }
            case .tag(let tag): if !item.tags.contains(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) { return false }
            case .color(let family): if item.dominantColorFamily != family { return false }
            }
            if keywords.isEmpty { return true }
            let haystack = searchText(item)
            return keywords.allSatisfy { haystack.contains($0) }
        }
        if request.filter != .recent {
            matches.sort { a, b in
                switch request.sort {
                case .nameAscending:
                    let result = a.name.localizedStandardCompare(b.name)
                    if result == .orderedSame { return a.dateAdded > b.dateAdded }
                    return result == .orderedAscending
                case .nameDescending:
                    let result = a.name.localizedStandardCompare(b.name)
                    if result == .orderedSame { return a.dateAdded > b.dateAdded }
                    return result == .orderedDescending
                case .newest:
                    return a.dateAdded > b.dateAdded
                case .oldest:
                    return a.dateAdded < b.dateAdded
                case .resolution:
                    let lhs = a.pixelWidth * a.pixelHeight
                    let rhs = b.pixelWidth * b.pixelHeight
                    if lhs == rhs { return a.name.localizedStandardCompare(b.name) == .orderedAscending }
                    return lhs > rhs
                case .favoritesFirst:
                    let af = request.favorites.contains(a.id)
                    let bf = request.favorites.contains(b.id)
                    if af != bf { return af }
                    let result = a.name.localizedStandardCompare(b.name)
                    return result == .orderedAscending
                case .lastUsed:
                    let da = a.lastUsedAt ?? .distantPast
                    let db = b.lastUsedAt ?? .distantPast
                    if da == db { return a.name.localizedStandardCompare(b.name) == .orderedAscending }
                    return da > db
                case .ratingDescending:
                    if a.rating == b.rating { return a.name.localizedStandardCompare(b.name) == .orderedAscending }
                    return a.rating > b.rating
                }
            }
        }
        cached = (request, matches, Date())
        return matches
    }
}
