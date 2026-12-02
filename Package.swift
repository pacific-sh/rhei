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
        // The note, its history and search, and sync. The iOS app will reuse it.
        .target(name: "RheiCore"),
        // The macOS app.
        .executableTarget(name: "Rhei", dependencies: ["RheiCore"]),
        .testTarget(name: "RheiCoreTests", dependencies: ["RheiCore"]),
        .testTarget(name: "RheiTests", dependencies: ["Rhei", "RheiCore"]),
    ]
)
