// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Trope",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .executable(name: "Trope", targets: ["Trope"]),
        .library(name: "TropeCore", targets: ["TropeCore"]),
    ],
    targets: [
        // Platform-independent: the note's history, search, and (on macOS) git.
        // The iOS app will reuse it.
        .target(name: "TropeCore"),
        // The macOS app.
        .executableTarget(name: "Trope", dependencies: ["TropeCore"]),
        .testTarget(name: "TropeCoreTests", dependencies: ["TropeCore"]),
    ]
)
