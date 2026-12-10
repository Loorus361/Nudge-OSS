// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NudgeCore",
    defaultLocalization: "de",
    platforms: [
        .iOS(.v18)
    ],
    products: [
        .library(
            name: "NudgeCore",
            targets: ["NudgeCore"]
        )
    ],
    targets: [
        .target(
            name: "NudgeCore",
            path: "Sources/NudgeCore"
        )
    ]
)
