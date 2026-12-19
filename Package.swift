// swift-tools-version: 6.0
import Foundation
import PackageDescription

// shortcut: the CLT-only toolchain's Swift Build backend sometimes drops the
// TestingMacros plugin from the test compile command. Point the compiler at the
// bundled plugin when Command Line Tools is the active developer dir; a full
// Xcode toolchain needs nothing. Remove once the CLT toolchain is fixed.
let cltTestingPlugins =
    "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing"

func usesCommandLineTools() -> Bool {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/xcode-select")
    process.arguments = ["-p"]
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice

    do {
        try process.run()
        process.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let path = String(decoding: data, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return path == "/Library/Developer/CommandLineTools"
    } catch {
        return false
    }
}

let testingMacroSettings: [SwiftSetting] =
    usesCommandLineTools() &&
    FileManager.default.fileExists(
        atPath: cltTestingPlugins + "/libTestingMacros.dylib"
    )
    ? [.unsafeFlags(["-plugin-path", cltTestingPlugins])]
    : []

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
            dependencies: ["BanishCore"],
            swiftSettings: testingMacroSettings
        )
    ],
    swiftLanguageModes: [.v5]
)
