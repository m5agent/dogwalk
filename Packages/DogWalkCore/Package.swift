// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DogWalkCore",
    defaultLocalization: "zh-Hans",
    platforms: [
        .iOS(.v18),
        .watchOS(.v11),
        .macOS(.v15)
    ],
    products: [
        .library(
            name: "DogWalkCore",
            targets: ["DogWalkCore"]
        )
    ],
    targets: [
        .target(
            name: "DogWalkCore",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "DogWalkCoreTests",
            dependencies: ["DogWalkCore"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        )
    ]
)
