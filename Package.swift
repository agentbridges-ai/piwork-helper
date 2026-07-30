// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "piwork-helper",
    platforms: [
        .macOS(.v13),
    ],
    products: [
        .executable(name: "piwork-helper", targets: ["PiworkHelper"]),
    ],
    targets: [
        .executableTarget(
            name: "PiworkHelper",
            path: "Sources/PiworkHelper"
        ),
        .testTarget(
            name: "PiworkHelperTests",
            dependencies: ["PiworkHelper"],
            path: "Tests/PiworkHelperTests"
        ),
    ]
)
