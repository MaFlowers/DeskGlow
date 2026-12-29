// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "DeskGlow",
    defaultLocalization: "zh-Hans",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "DeskGlow", targets: ["DeskGlow"])
    ],
    targets: [
        .executableTarget(
            name: "DeskGlow",
            path: "Sources/DeskGlow"
        )
    ]
)
