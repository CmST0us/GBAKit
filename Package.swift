// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "GBAKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "GBAKit", targets: ["GBAKit"]),
        .executable(name: "GBARunner", targets: ["GBARunner"]),
    ],
    targets: [
        .target(
            name: "GBAKit",
            swiftSettings: [
                .unsafeFlags(["-cross-module-optimization"], .when(configuration: .release)),
            ]
        ),
        .systemLibrary(
            name: "CSDL2",
            pkgConfig: "sdl2",
            providers: [
                .brew(["sdl2"]),
                .apt(["libsdl2-dev"]),
            ]
        ),
        .executableTarget(
            name: "GBARunner",
            dependencies: ["GBAKit", "CSDL2"]
        ),
        .testTarget(name: "GBAKitTests", dependencies: ["GBAKit"]),
    ]
)
