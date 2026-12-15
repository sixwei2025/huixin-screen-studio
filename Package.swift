// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "HuixinScreenStudio",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "HuixinScreenStudio", targets: ["HuixinScreenStudio"])
    ],
    targets: [
        .executableTarget(
            name: "HuixinScreenStudio",
            path: "Sources/HuixinScreenStudio",
            linkerSettings: [
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("CoreMedia"),
                .linkedFramework("CoreImage"),
                .linkedFramework("CoreVideo"),
                .linkedFramework("Metal"),
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI")
            ]
        )
    ]
)
