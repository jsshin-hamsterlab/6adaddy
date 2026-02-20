// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "SixadaddyFnDictation",
    platforms: [
        .macOS(.v15),
    ],
    products: [
        .executable(
            name: "SixadaddyFnDictation",
            targets: ["SixadaddyFnDictation"]
        ),
    ],
    dependencies: [
        .package(url: "https://github.com/swiftlang/swift-testing.git", from: "6.2.0"),
    ],
    targets: [
        .executableTarget(
            name: "SixadaddyFnDictation",
            resources: [
                .process("Resources"),
            ]
        ),
        .testTarget(
            name: "SixadaddyFnDictationTests",
            dependencies: [
                "SixadaddyFnDictation",
                .product(name: "Testing", package: "swift-testing"),
            ]
        ),
    ]
)
