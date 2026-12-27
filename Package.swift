// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "MacManager",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "MacManager", targets: ["MacClean"]),
        .executable(name: "MacManagerMenu", targets: ["MacCleanMenu"]),
        .executable(name: "MacManagerBrowser", targets: ["MacManagerBrowser"]),
        .executable(name: "MacManagerLid", targets: ["MacManagerLid"]),
        .library(name: "MacCleanKit", targets: ["MacCleanKit"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0"),
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1"),
    ],
    targets: [
        .target(
            name: "CManagerArchive",
            path: "Sources/CManagerArchive",
            publicHeadersPath: "include",
            linkerSettings: [.linkedLibrary("archive")]
        ),
        .executableTarget(
            name: "MacClean",
            dependencies: [
                "MacCleanKit",
                "CManagerArchive",
                "LidBridge",
                .product(name: "GRDB", package: "GRDB.swift"),
                .product(name: "Sparkle", package: "Sparkle"),
            ],
            path: "Sources/MacClean",
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .executableTarget(
            name: "MacCleanMenu",
            dependencies: ["MacCleanKit"],
            path: "Sources/MacCleanMenu"
        ),
        .executableTarget(name: "MacManagerBrowser"),
        .target(name: "LidBridge"),
        .executableTarget(name: "MacManagerLid", dependencies: ["LidBridge"]),
        .target(
            name: "MacCleanKit",
            dependencies: [],
            path: "Sources/MacCleanKit"
        ),
        .target(
            name: "MacCleanTestSupport",
            dependencies: ["MacCleanKit"],
            path: "Tests/MacCleanTestSupport"
        ),
        .testTarget(
            name: "MacCleanTests",
            dependencies: ["MacClean", "MacCleanKit", "MacCleanTestSupport"],
            path: "Tests/MacCleanTests"
        ),
        .testTarget(
            name: "MacCleanKitTests",
            dependencies: ["MacCleanKit", "MacCleanTestSupport"],
            path: "Tests/MacCleanKitTests"
        ),
    ]
)
