// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "cth470d",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "cth470d", targets: ["cth470d"]),
        .library(name: "CTH470Core", targets: ["CTH470Core"]),
    ],
    targets: [
        // Pure logic: packet decoding, area mapping, gestures, config. No I/O, fully unit-tested.
        .target(name: "CTH470Core"),
        // The menu-bar driver: IOHID input, CGEvent output, status menu.
        .executableTarget(
            name: "cth470d",
            dependencies: ["CTH470Core"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(name: "CTH470CoreTests", dependencies: ["CTH470Core"]),
    ]
)
