// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Bloqus",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "BloqusCore", targets: ["BloqusCore"]),
        .executable(name: "bloqusctl", targets: ["bloqusctl"]),
        .executable(name: "Bloqus", targets: ["Bloqus"]),
    ],
    targets: [
        .target(name: "BloqusCore"),
        .executableTarget(name: "bloqusctl", dependencies: ["BloqusCore"]),
        .executableTarget(
            name: "Bloqus",
            dependencies: ["BloqusCore"],
            // Code AppKit / AppleScript : le mode Swift 5 évite des contorsions de concurrence inutiles ici.
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(name: "BloqusCoreTests", dependencies: ["BloqusCore"]),
    ]
)
