// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Rhei",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .executable(name: "Rhei", targets: ["Rhei"]),
        .library(name: "RheiCore", targets: ["RheiCore"]),
    ],
    targets: [
        // Platform-independent: the note's history, search, and (on macOS) git.
        // The iOS app will reuse it.
        .target(name: "RheiCore"),
        // The macOS app.
        .executableTarget(name: "Rhei", dependencies: ["RheiCore"]),
        .testTarget(name: "RheiCoreTests", dependencies: ["RheiCore"]),
    ]
)
