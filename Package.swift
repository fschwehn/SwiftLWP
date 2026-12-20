// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "SwiftLWP",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "LWPCodec", targets: ["LWPCodec"]),
        .library(name: "LWPTransport", targets: ["LWPTransport"]),
        .library(name: "BoostKit", targets: ["BoostKit"]),
        .executable(name: "boostctl", targets: ["boostctl"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.8.0")
    ],
    targets: [
        .target(name: "LWPCodec"),
        .target(name: "LWPTransport", dependencies: ["LWPCodec"]),
        .target(name: "BoostKit", dependencies: ["LWPCodec", "LWPTransport"]),
        .executableTarget(
            name: "boostctl",
            dependencies: [
                "BoostKit", "LWPCodec", "LWPTransport",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ]
        ),
        .testTarget(name: "LWPCodecTests", dependencies: ["LWPCodec"]),
        .testTarget(name: "LWPTransportTests", dependencies: ["LWPTransport"]),
        .testTarget(name: "BoostKitTests", dependencies: ["BoostKit"]),
        .testTarget(name: "boostctlTests", dependencies: ["boostctl"]),
    ],
    swiftLanguageModes: [.v6]
)
