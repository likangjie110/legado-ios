// swift-tools-version: 6.0
import PackageDescription

/// LegadoCore —— legado-ios 的数据层与纯业务逻辑（无 UIKit 依赖，可在 macOS 上独立编译/测试）。
///
/// 说明：tools 6.0 使 `swift test` 能自动使用工具链自带的 Swift Testing 框架
/// （裸 CommandLineTools 环境无 XCTest）；两个 target 均显式切回 Swift 5 语言模式，
/// 避免 strict concurrency 严格检查（后续按需逐步收紧）。
let package = Package(
    name: "LegadoCore",
    platforms: [
        .iOS(.v16),
        .macOS(.v13)
    ],
    products: [
        .library(name: "LegadoCore", targets: ["LegadoCore"])
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0"),
        .package(url: "https://github.com/scinfu/SwiftSoup.git", from: "2.7.0"),
        .package(url: "https://github.com/cezheng/Fuzi.git", from: "3.1.0"),
        .package(url: "https://github.com/weichsel/ZIPFoundation.git", from: "0.9.19"),
        // 快照测试（仅 iOS LegadoSnapshotTests 使用；核心层不引用其产品）
        .package(url: "https://github.com/pointfreeco/swift-snapshot-testing", from: "1.17.0")
    ],
    targets: [
        .target(
            name: "LegadoCore",
            dependencies: [
                .product(name: "GRDB", package: "GRDB.swift"),
                .product(name: "SwiftSoup", package: "SwiftSoup"),
                .product(name: "Fuzi", package: "Fuzi"),
                .product(name: "ZIPFoundation", package: "ZIPFoundation")
            ],
            resources: [
                .copy("Resources/web"),          // Vue 前端目录（保留目录名）
                .process("Resources/schema-v1.sql"),
                .process("Resources/chinese-s2t.json"),
                .process("Resources/chinese-t2s.json")
            ],
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .testTarget(
            name: "LegadoCoreTests",
            dependencies: ["LegadoCore"],
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
