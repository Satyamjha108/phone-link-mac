// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PhoneLinkMac",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "PhoneLinkCore", targets: ["PhoneLinkCore"]),
        .executable(name: "PhoneLinkMac", targets: ["PhoneLinkMac"])
    ],
    targets: [
        .target(
            name: "PhoneLinkCore",
            path: "Sources/PhoneLinkCore"
        ),
        .executableTarget(
            name: "PhoneLinkMac",
            dependencies: ["PhoneLinkCore"],
            path: "Sources/PhoneLinkMac"
        ),
        .testTarget(
            name: "PhoneLinkCoreTests",
            dependencies: ["PhoneLinkCore"],
            path: "Tests/PhoneLinkCoreTests"
        )
    ]
)
