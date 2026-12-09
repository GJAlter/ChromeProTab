// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ChromeProTab",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "ChromeProTabCore"),
        .executableTarget(name: "ChromeProTab", dependencies: ["ChromeProTabCore"]),
        .testTarget(name: "ChromeProTabCoreTests", dependencies: ["ChromeProTabCore"]),
    ],
    swiftLanguageModes: [.v5]
)
