// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "LidKeep",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "LidKeep", targets: ["LidKeep"])
    ],
    targets: [
        .executableTarget(
            name: "LidKeep",
            path: "Sources/LidKeep",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("IOKit"),
                .linkedFramework("UserNotifications")
            ]
        )
    ]
)
