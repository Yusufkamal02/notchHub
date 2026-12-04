// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "NotchHub",
    defaultLocalization: "id",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "NotchHub",
            path: "Sources/NotchHub",
            linkerSettings: [
                .linkedFramework("Carbon"),
                .linkedFramework("ApplicationServices"),
            ]
        )
    ]
)
