// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "AuraDisk",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "AuraDiskCore",
            targets: ["AuraDiskCore"]
        ),
        .executable(
            name: "AuraDisk",
            targets: ["AuraDisk"]
        )
    ],
    targets: [
        .target(
            name: "AuraDiskCore",
            dependencies: [],
            linkerSettings: [
                .linkedFramework("DiskArbitration"),
                .linkedFramework("IOKit")
            ]
        ),
        .executableTarget(
            name: "AuraDisk",
            dependencies: ["AuraDiskCore"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("QuickLookUI"),
                .linkedFramework("UniformTypeIdentifiers")
            ]
        ),
        .testTarget(
            name: "AuraDiskCoreTests",
            dependencies: ["AuraDiskCore"]
        )
    ]
)
