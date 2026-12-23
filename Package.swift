// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Lumen",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Lumen", targets: ["Lumen"])
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.11.1")
    ],
    targets: [
        .executableTarget(
            name: "Lumen",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            linkerSettings: [
                // Where Lumen.app keeps Sparkle.framework.
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
                .linkedFramework("IOKit"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("AppKit"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(name: "LumenTests", dependencies: ["Lumen"])
    ]
)
