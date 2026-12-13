// swift-tools-version: 6.0
import Foundation
import PackageDescription

// Some Command Line Tools builds omit the nested Testing plugin directory
// on incremental builds. Supply it only to the test target when installed.
let developer = Context.environment["DEVELOPER_DIR"] ?? "/Library/Developer/CommandLineTools"
let testingPlugins = developer + "/usr/lib/swift/host/plugins/testing"
let testingSettings: [SwiftSetting] = FileManager.default.fileExists(atPath: testingPlugins + "/libTestingMacros.dylib")
    ? [.unsafeFlags(["-plugin-path", testingPlugins])] : []

let package = Package(
    name: "LabelStudio",
    defaultLocalization: "es",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "LabelCore", targets: ["LabelCore"]),
        .executable(name: "LabelStudio", targets: ["LabelStudio"]),
    ],
    targets: [
        .target(name: "LabelCore"),
        .executableTarget(name: "LabelStudio", dependencies: ["LabelCore"]),
        .testTarget(name: "LabelCoreTests", dependencies: ["LabelCore"], swiftSettings: testingSettings),
        .testTarget(name: "LabelStudioTests", dependencies: ["LabelStudio", "LabelCore"], swiftSettings: testingSettings),
    ]
)
