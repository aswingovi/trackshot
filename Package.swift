// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "TrackShot",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "TrackShotCore",
            targets: ["TrackShotCore"]
        ),
        .executable(
            name: "TrackShotApp",
            targets: ["TrackShotApp"]
        )
    ],
    targets: [
        .target(
            name: "TrackShotCore",
            dependencies: [],
            path: "Sources/TrackShotCore",
            linkerSettings: [
                .linkedFramework("CoreGraphics"),
                .linkedFramework("AppKit")
            ]
        ),
        .executableTarget(
            name: "TrackShotApp",
            dependencies: ["TrackShotCore"],
            path: "Sources/TrackShotApp"
        ),
        .testTarget(
            name: "TrackShotCoreTests",
            dependencies: ["TrackShotCore"],
            path: "Tests/TrackShotCoreTests"
        )
    ]
)
