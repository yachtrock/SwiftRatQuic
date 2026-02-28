// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "SwiftRatQuic",
    platforms: [
        .iOS(.v16),
        .macOS(.v13),
    ],
    products: [
        .library(
            name: "SwiftRatQuic",
            targets: ["SwiftRatQuic"]
        ),
    ],
    dependencies: [
        // Uncomment once RatQuic is accessible as a Swift package:
        // .package(url: "https://github.com/yachtrock/RatQuic.git", from: "1.0.0"),
    ],
    targets: [
        .target(
            name: "SwiftRatQuic",
            dependencies: [
                // .product(name: "RatQuic", package: "RatQuic"),
            ]
        ),
        .testTarget(
            name: "SwiftRatQuicTests",
            dependencies: ["SwiftRatQuic"]
        ),
    ]
)
