// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Nookwell",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "Nookwell", targets: ["Nookwell"]),
        .library(name: "NookwellCore", targets: ["NookwellCore"])
    ],
    targets: [
        // Plain Foundation logic: palette, folders, navigation. No UI, so it is unit-testable on CI.
        .target(
            name: "NookwellCore",
            resources: [.copy("Resources/Palette.json")]
        ),
        // The SwiftUI + AppKit app shell.
        .executableTarget(
            name: "Nookwell",
            dependencies: ["NookwellCore"]
        ),
        .testTarget(
            name: "NookwellCoreTests",
            dependencies: ["NookwellCore"]
        )
    ],
    swiftLanguageModes: [.v5]
)
