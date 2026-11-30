// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "waked",
    platforms: [
        .macOS(.v13),
    ],
    products: [
        .library(name: "WakedCore", targets: ["WakedCore"]),
        .executable(name: "waked", targets: ["waked"]),
    ],
    targets: [
        .target(
            name: "WakedCore",
            path: "Sources/WakedCore"
        ),
        .executableTarget(
            name: "waked",
            dependencies: ["WakedCore"],
            path: "Sources/waked",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("IOKit"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("ServiceManagement"),
            ]
        ),
        .testTarget(
            name: "WakedCoreTests",
            dependencies: ["WakedCore"],
            path: "Tests/WakedCoreTests"
        ),
    ]
)
