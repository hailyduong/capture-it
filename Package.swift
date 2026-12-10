// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CaptureIt",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(
            name: "CaptureIt",
            targets: ["CaptureIt"]
        )
    ],
    targets: [
        .executableTarget(
            name: "CaptureIt",
            path: "Sources/CaptureIt",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("CoreImage"),
                .linkedFramework("Carbon")
            ]
        ),
        .testTarget(
            name: "CaptureItTests",
            dependencies: ["CaptureIt"],
            path: "Tests/CaptureItTests"
        )
    ]
)
