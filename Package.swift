// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Banish",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "BanishCore",
            targets: ["BanishCore"]
        ),
        .executable(
            name: "Banish",
            targets: ["Banish"]
        )
    ],
    targets: [
        .target(
            name: "BanishCore"
        ),
        .executableTarget(
            name: "Banish",
            dependencies: ["BanishCore"]
        ),
        .testTarget(
            name: "BanishCoreTests",
            dependencies: ["BanishCore"]
        )
    ],
    swiftLanguageModes: [.v5]
)
