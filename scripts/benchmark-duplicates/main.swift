import Foundation

// 不读写媒体。构造相同分辨率、大小相近的一组记录，覆盖候选数最多的情况。
guard CommandLine.arguments.count == 2, let count = Int(CommandLine.arguments[1]),
      (2...10_000).contains(count) else {
    print("请指定 2 到 10000 条记录")
    exit(1)
}
let items = (0..<count).map { index in
    let name = "\(index).jpg"
    return Wallpaper(
        id: UUID(), name: "Photo \(index)", url: URL(fileURLWithPath: "/tmp/" + name, isDirectory: false),
        kind: .image, source: .library(relativePath: name), pixelWidth: 3840, pixelHeight: 2160,
        fileSize: Int64(4_000_000 + index), duration: nil, folderName: nil, folderPath: nil, dateAdded: Date()
    )
}
var times: [Double] = []
for _ in 0..<5 {
    let start = ProcessInfo.processInfo.systemUptime
    let groups = WallpaperRules.suspectedDuplicates(in: items)
    let references = groups.values.reduce(0) { $0 + $1.count }
    let elapsed = (ProcessInfo.processInfo.systemUptime - start) * 1000
    times.append(elapsed)
    print("items", count, "groups", groups.count, "stored IDs", references)
}
print("median_ms", times.sorted()[times.count / 2])
