// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "QuickImg",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "QuickImg", targets: ["QuickImg"]),
        .library(name: "QuickImgCore", targets: ["QuickImgCore"])
    ],
    targets: [
        .target(
            name: "QuickImgCore",
            path: "Sources/QuickImgCore"
        ),
        .executableTarget(
            name: "QuickImg",
            dependencies: ["QuickImgCore"],
            path: "Sources/QuickImg"
        ),
        .testTarget(
            name: "QuickImgTests",
            dependencies: ["QuickImgCore"],
            path: "Tests/QuickImgTests"
        )
    ]
)
